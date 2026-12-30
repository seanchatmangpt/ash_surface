defmodule AshSurface.Compiler.Section do
  @moduledoc """
  Behaviour for one IR section builder.

  A section receives the compiler's normalized action map entry for a single
  discovered public action and the shared compile context, and returns its
  slice of the `AshSurface.IR`. Sections must not rediscover Ash
  resource/action semantics: discovery happened exactly once before any
  section runs, and everything discovered is in the two arguments.

  ## Callback arguments

    * `action` — the normalized action entry (plain map): `:id`, `:resource`,
      `:resource_name`, `:action`, `:action_type`, `:inputs`, `:outputs`.
    * `context` — the shared context map: `:discovery` (the single discovery
      receipt, same token for every action of one compile), `:action_id`,
      and `:source` (the admitted source as passed to `compile/2`).

  """

  @callback build(action :: map(), context :: map()) :: {:ok, term()} | {:error, term()}
end

defmodule AshSurface.Compiler do
  @moduledoc """
  AshTypescript-style orchestrator: admitted source -> `[%AshSurface.IR{}]`.

  The pipeline is, by law, exactly:

      DiscoverOnce -> Normalize -> per-action section builders -> IR assembly

    * **DiscoverOnce** — the source (an `%Ash.Info.Manifest{}` or an
      `Ash.Domain` module) is read exactly once per compile, whatever the
      number of actions or sections. The pass mints a unique discovery
      receipt token that every section invocation of the same compile
      observes, which makes double discovery observable from section state.
    * **Normalize** — every discovered action is flattened into a plain,
      deterministic action map keyed by `"Resource.action"` id. The digest
      is computed over this map.
    * **Section builders** — each section key (`:ash`, `:semantic`,
      `:capability`, `:presentation`, `:schema`) is bound to a module
      implementing `AshSurface.Compiler.Section` and is invoked once per
      action, in the declared keyword order.
    * **IR assembly** — one `%AshSurface.IR{}` per action, carrying the
      shared digest, sorted by action id.

  The digest reuses the frozen `AshSurface` canon (`canonical_term` ->
  `term_to_binary` -> SHA-256 -> lower hex) over the normalized action map,
  so it is stable across map insertion order while remaining sensitive to
  every action fact.

  The default section modules are the `AshSurface.Compiler.Section.*`
  adapters (`lib/ash_surface/compiler/section/*.ex`), which bridge the real
  edge-owner builders (`AshTruth`, `Semantic`, `Capability`, `Presentation`,
  `Schema`); a missing or non-conforming module fails closed with a typed
  error instead of being silently skipped. `compile/2`'s `:sections`
  override replaces the default bindings wholesale — it exists for tests
  (inline doubles) and for callers that need a different section set.
  """

  alias Ash.Info.Manifest
  alias AshSurface.Compiler.IR.Fragments
  alias AshSurface.Compiler.ResourceFacts
  alias AshSurface.Compiler.TypeFacts
  alias AshSurface.IR

  @ir_version "26.10.8"

  @section_keys [:ash, :semantic, :capability, :presentation, :schema]

  @default_sections [
    ash: AshSurface.Compiler.Section.Ash,
    semantic: AshSurface.Compiler.Section.Semantic,
    capability: AshSurface.Compiler.Section.Capability,
    presentation: AshSurface.Compiler.Section.Presentation,
    schema: AshSurface.Compiler.Section.Schema
  ]

  @doc """
  Compiles an admitted source with the default section bindings.

  The default bindings name the orchestrator-facing `AshSurface.Compiler.Section.*`
  adapters (landed by gapfix-adapters-001; this example was re-pinned at
  integration — it previously pinned the `{:invalid_section_module, ...}`
  refusal from the era before they landed). An admitted source with no
  public actions compiles to the empty IR list, never an error:

      iex> AshSurface.Compiler.compile(%Ash.Info.Manifest{entrypoints: []})
      {:ok, []}
  """
  @spec compile(Manifest.t() | atom()) :: {:ok, [IR.t()]} | {:error, term()}
  def compile(source), do: compile(source, [])

  @doc """
  Compiles an admitted source into one IR per discovered public action.

  ## Options

    * `:output_field_formatter` — output formatter for emitted keys during this compile
      (process-scoped `AshSurface.FieldName.with_formatter/2`); default
      `AshSurface.Config.output_field_formatter/0`.
    * `:sections` — keyword list binding section keys to modules
      implementing `AshSurface.Compiler.Section`. Replaces the defaults
      wholesale; the keyword order is the invocation order.

  ## Examples

      An empty `:sections` list is refused — the IR is whole, never nil-filled:

          iex> AshSurface.Compiler.compile(%Ash.Info.Manifest{entrypoints: []}, sections: [])
          {:error, :no_sections}

      A partial binding names the missing keys in declared order:

          iex> sections = [ash: AshSurface.Compiler.Presentation]
          iex> AshSurface.Compiler.compile(%Ash.Info.Manifest{entrypoints: []}, sections: sections)
          {:error, {:missing_section_keys, [:semantic, :capability, :presentation, :schema]}}
  """
  @spec compile(Manifest.t() | atom(), keyword()) :: {:ok, [IR.t()]} | {:error, term()}
  def compile(source, opts) do
    case Keyword.fetch(opts, :output_field_formatter) do
      {:ok, formatter} ->
        AshSurface.FieldName.with_formatter(formatter, fn -> do_compile(source, opts) end)

      :error ->
        do_compile(source, opts)
    end
  end

  defp do_compile(source, opts) do
    with {:ok, sections} <- sections(opts),
         {:ok, actions, receipt} <- discover_once(source) do
      assemble(actions, sections, receipt, source)
    end
  end

  ## DiscoverOnce

  defp discover_once(%Manifest{entrypoints: entrypoints}) do
    actions =
      entrypoints
      |> Enum.map(fn entrypoint ->
        normalize_action(entrypoint.resource, entrypoint.action)
      end)
      |> Map.new(&{&1.id, &1})

    {:ok, actions, receipt(:manifest, map_size(actions))}
  end

  defp discover_once(domain) when is_atom(domain) do
    Code.ensure_loaded(domain)

    if function_exported?(domain, :spark_is, 0) and domain.spark_is() == Ash.Domain do
      actions =
        for resource <- domain |> Ash.Domain.Info.resources() |> Enum.sort(),
            action <- Ash.Resource.Info.actions(resource),
            action.public?,
            into: %{} do
          normalized = normalize_action(resource, action)
          {normalized.id, normalized}
        end

      {:ok, actions, receipt(:domain, map_size(actions))}
    else
      {:error, {:unsupported_source, domain}}
    end
  end

  defp discover_once(source), do: {:error, {:unsupported_source, source}}

  defp receipt(kind, count) do
    %{
      token: :erlang.unique_integer([:positive, :monotonic]),
      kind: kind,
      actions: count
    }
  end

  ## Normalize

  defp normalize_action(resource, action) do
    normalized = normalize_base(resource, action)
    facts = ResourceFacts.build(resource, action)
    returns = returns_facts(action)

    normalized
    |> Map.put(:returns_facts, returns)
    |> Map.put(
      :embedded_resources,
      (Enum.map(normalized.inputs, & &1.type_facts) ++ List.wrap(returns))
      |> TypeFacts.embedded_resources()
    )
    |> Map.merge(Map.delete(facts, :get?))
    |> Map.put(:get?, normalized.get? or facts.get?)
  end

  # A generic action's declared return type as the string-keyed definition
  # (`%{"type" => ...}`) the schema renderers consume; nil for CRUD actions
  # and for generic actions that declare no return.
  defp returns_facts(%Manifest.Action{type: :action, returns: %Ash.Info.Manifest.Type{} = type}),
    do: TypeFacts.analyze_type(type).definition

  defp returns_facts(%{type: :action, returns: returns} = action) when not is_nil(returns),
    do: returns |> TypeFacts.analyze(Map.get(action, :constraints)) |> Map.fetch!(:definition)

  defp returns_facts(_action), do: nil

  # One normalized input: every fact the schema/ash sections need, derived
  # once by `TypeFacts` (the single definition builder). `type_facts` is the
  # string-keyed definition ZodType/EmbeddedSchema/UnionSchema consume.
  defp input_entry(input, analysis, has_default) do
    %{
      name: to_string(Map.get(input, :name)),
      type: if(analysis.kind == "unknown", do: nil, else: analysis.kind),
      allow_nil: Map.get(input, :allow_nil?) != false,
      has_default: has_default,
      required: Map.get(input, :required?),
      constraints: analysis.declared_constraints,
      subtype_of: analysis.subtype_of,
      subtype_constraints: analysis.subtype_constraints,
      type_facts: analysis.definition
    }
  end

  # Manifest actions carry the unified inputs (arguments plus accepted
  # attributes) with explicit `allow_nil?`/`has_default?` facts, the resolved
  # type kind, and the `custom.ash_surface` envelope. The kind is read from
  # the manifest's own resolved `Ash.Info.Manifest.Type` — delegated fact,
  # never re-derived. `custom` rides the normalized entry so the presentation
  # adapter reads the envelope without a second discovery pass.
  defp normalize_base(resource, %Manifest.Action{} = action) do
    %{
      id: action_id(resource, action.name),
      resource: resource,
      resource_name: module_name(resource),
      action: action.name,
      action_type: action.type,
      get?: Map.get(action, :get?) == true,
      pagination: pagination_facts(Map.get(action, :pagination)),
      custom: Map.get(action, :custom) || %{},
      inputs:
        action.inputs
        |> Kernel.||([])
        |> Enum.map(
          &input_entry(&1, TypeFacts.analyze_type(Map.get(&1, :type)), Map.get(&1, :has_default?) == true)
        )
        |> Enum.sort_by(& &1.name),
      outputs:
        action.metadata
        |> Kernel.||([])
        |> Enum.map(&to_string(&1.name))
        |> Enum.sort()
    }
  end

  # Raw Ash actions (domain discovery) expose public arguments; optionality
  # is derived from `allow_nil?` and the presence of a default. The type kind
  # is Ash's own short-name registry (the same inversion `AshTruth` uses);
  # types outside the registry carry nil — UNKNOWN, never a guessed kind.
  defp normalize_base(resource, action) do
    %{
      id: action_id(resource, action.name),
      resource: resource,
      resource_name: module_name(resource),
      action: action.name,
      action_type: action.type,
      get?: Map.get(action, :get?) == true,
      pagination: pagination_facts(Map.get(action, :pagination)),
      custom: Map.get(action, :custom) || %{},
      inputs:
        action.arguments
        |> Kernel.||([])
        |> Enum.filter(&(Map.get(&1, :public?) == true))
        |> Enum.map(
          &input_entry(
            &1,
            TypeFacts.analyze(Map.get(&1, :type), Map.get(&1, :constraints)),
            not is_nil(Map.get(&1, :default))
          )
        )
        |> Enum.sort_by(& &1.name),
      outputs:
        action.metadata
        |> Kernel.||([])
        |> Enum.map(&to_string(&1.name))
        |> Enum.sort()
    }
  end

  # Pagination facts, verbatim from the manifest/Ash action (nil when the
  # action declares none). Manifest uses `countable?`, raw Ash `countable`.
  defp pagination_facts(nil), do: nil
  defp pagination_facts(false), do: nil

  defp pagination_facts(%{} = p) do
    %{
      offset?: Map.get(p, :offset?) == true,
      keyset?: Map.get(p, :keyset?) == true,
      required?: Map.get(p, :required?) == true,
      countable?: (Map.get(p, :countable?) || Map.get(p, :countable)) in [true, :by_default],
      default_limit: Map.get(p, :default_limit),
      max_page_size: Map.get(p, :max_page_size)
    }
  end

  defp action_id(resource, action_name) do
    "#{module_name(resource)}.#{action_name}"
  end

  ## Sections

  defp sections(opts) do
    case Keyword.get(opts, :sections, @default_sections) do
      sections when is_list(sections) ->
        # keyword? first: Keyword.keys/1 raises on a non-keyword list, which
        # would turn this typed refusal into an ArgumentError.
        if Keyword.keyword?(sections) do
          validate_section_keys(sections)
        else
          {:error, {:sections_must_bind_keys_to_modules, sections}}
        end

      other ->
        {:error, {:sections_must_bind_keys_to_modules, other}}
    end
  end

  defp validate_section_keys(sections) do
    keys = Keyword.keys(sections)
    unknown = Enum.uniq(keys -- @section_keys)
    missing = @section_keys -- keys

    cond do
      keys == [] ->
        {:error, :no_sections}

      unknown != [] ->
        {:error, {:unknown_section_keys, unknown}}

      true ->
        with {:ok, sections} <- ensure_section_modules(sections) do
          if missing == [] do
            {:ok, sections}
          else
            {:error, {:missing_section_keys, missing}}
          end
        end
    end
  end

  defp ensure_section_modules(sections) do
    sections
    |> Enum.reduce_while({:ok, sections}, fn {key, module}, {:ok, acc} ->
      Code.ensure_loaded(module)

      if function_exported?(module, :build, 2) do
        {:cont, {:ok, acc}}
      else
        {:halt, {:error, {:invalid_section_module, key, module}}}
      end
    end)
  end

  ## IR assembly

  defp assemble(actions, sections, receipt, source) do
    digest = digest(actions)

    actions
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce_while({:ok, []}, fn {id, action}, {:ok, irs} ->
      context = %{discovery: receipt, action_id: id, source: source}

      case with(:ok <- check_field_names(action), do: build_sections(action, context, sections)) do
        {:ok, built} ->
          built = %{built | schema: Fragments.enrich(built.schema, action)}

          {:cont,
           {:ok,
            [
              %IR{
                version: @ir_version,
                digest: digest,
                ash: built.ash,
                semantic: built.semantic,
                capability: built.capability,
                presentation: built.presentation,
                schema: built.schema
              }
              | irs
            ]}}

        {:error, reason} ->
          {:halt, {:error, {:section_failed, id, reason}}}
      end
    end)
    |> case do
      {:ok, irs} -> {:ok, Enum.reverse(irs)}
      error -> error
    end
  end

  # Two fields (or two inputs) of one action sharing a client spelling is a typed refusal.
  defp check_field_names(action) do
    names = Enum.map(Map.get(action, :inputs) || [], & &1.name)

    case AshSurface.FieldName.action_inverse(action.resource, action.action, names) do
      {:ok, _} -> AshSurface.Compiler.EmittedKeys.check_resource_graph(action.resource)
      {:error, _} = error -> error
    end
  end

  defp build_sections(action, context, sections) do
    sections
    |> Enum.reduce_while({:ok, %{}}, fn {key, module}, {:ok, acc} ->
      case module.build(action, context) do
        {:ok, section} -> {:cont, {:ok, Map.put(acc, key, section)}}
        {:error, reason} -> {:halt, {:error, {key, reason}}}
      end
    end)
  end

  ## Digest (the frozen AshSurface canon, applied to the normalized map)

  defp digest(normalized), do: AshSurface.Digest.content_digest_sha512(normalized)

  defp module_name(module), do: module |> Module.split() |> Enum.join(".")
end
