defmodule AshSurface.IR.Codec do
  @moduledoc """
  Serialization and content addressing for `AshSurface.IR` — the ONE admitted
  five-section canon (`lib/ash_surface/ir.ex`: `ash | semantic | capability |
  presentation | schema`).

  [Reconciliation, chicago-codec-canon-034: this file previously carried a
  parallel five-section staging canon of its own — the `AshSurface.IR.Surface`
  struct (`actions | identity | profile | resources | transports`) left behind
  by the transition note of the wave that first owned the file. That parallel
  canon is retired. There is one IR canon, `AshSurface.IR`, and this codec is
  its single serialization and content-addressing owner. The former
  surface-contract staging shape was always the wrapper contract's own form
  (`AshSurface.Surface.contract`, produced by `AshSurface.from_manifest/2`),
  never a second IR.]

  Laws implemented here:

    * `to_map/1` — the canonical staging map of an admitted IR: exactly the
      string keys `"version"` plus the five section keys, each section a map
      of *all* its declared fields (string keys, sorted) or `nil` when the
      section is honestly absent. Nil-honesty holds at both levels: a nil
      section is `nil` (JSON `null`), never a fabricated empty map, and a nil
      *field* inside a present section is `null`, never dropped. Values are
      staged to their JSON-isomorphic form: embedded structs (the declared
      sub-shapes `%AshSurface.IR.Input{}`, `%AshSurface.IR.Output{}`,
      `%AshSurface.IR.Policy{}`, and any other struct fact) project to
      string-keyed field maps, atoms (never booleans or `nil`) render as their
      source-alias strings, and map keys stringify recursively; terms that
      already have a JSON-isomorphic form pass through unchanged. Terms with no
      JSON-isomorphic form (tuples, references, ...) pass through untouched
      so `from_map/1` can refuse them honestly — staging never fabricates a
      value. `digest` never enters the canonical map; the map is the digest
      preimage.
    * `from_map/1` — forward-tolerant inverse: the five section keys must be
      present (missing keys are typed-rejected), but *unknown extra keys are
      ignored* — a future IR version's new sections/fields cannot break this
      reader, and a carried `"digest"` is ignored in favor of the recomputed
      one. Section values must be `nil` or JSON-isomorphic maps (binary keys;
      UTF-8 string/number/boolean/nil leaves; lists; maps) — anything else is
      typed-rejected. The returned struct's `digest` is always recomputed from
      the admitted content.
    * `digest/1` — delegates to `AshSurface.Digest.content_digest_sha512/1`:
      ABI v2 SHA-512 over `:erlang.term_to_binary/2` with `[:deterministic]`
      of the canonical term (map keys stringified and sorted recursively;
      list order preserved and semantic), prefixed with `"sha512:"` and
      hex-encoded lowercase (128 hex characters).

  Key-order honesty: every canonical map is built with keys inserted in
  sorted order, and small maps iterate key-sorted (Erlang flatmaps), so Jason
  emits byte-stable canonical JSON. The *contractual* order-independence of
  the identity lives in `digest/1`, whose canon sorts keys before hashing.
  """

  alias AshSurface.IR

  @ash_fields ~w(action action_type inputs outputs policies resource)
  @capability_fields ~w(authority_required capability_id consequence_class receipt_required)
  @presentation_fields ~w(format group label order widget)
  @schema_fields ~w(aggregates aria calculations capability_flags error facts filter get input load nil_reasons output page response_zod selection sort tenant validation_error zod)
  @semantic_fields ~w(capability_iri ontology predicates shape_id subject_iri)

  @section_keys ~w(ash capability presentation schema semantic)

  @doc """
  Projects an admitted IR into its canonical staging map: `version` plus the
  five section keys, each section nil-honestly serialized (nil section ->
  nil; present section -> all declared fields, nil fields as nil, values
  staged to their JSON-isomorphic form).
  """
  @spec to_map(IR.t()) :: map()
  def to_map(%IR{} = ir) do
    %{
      "ash" => section_to_map(ir.ash, IR.Ash, @ash_fields),
      "capability" => section_to_map(ir.capability, IR.Capability, @capability_fields),
      "presentation" => section_to_map(ir.presentation, IR.Presentation, @presentation_fields),
      "schema" => section_to_map(ir.schema, IR.Schema, @schema_fields),
      "semantic" => section_to_map(ir.semantic, IR.Semantic, @semantic_fields),
      "version" => ir.version
    }
  end

  @doc """
  Forward-tolerant inverse of `to_map/1`.

  Requires the five section keys (each `nil` or a JSON-isomorphic map) and a
  string-or-nil `version`. Unknown top-level and section-internal keys are
  ignored. Recomputes the digest over the admitted content.
  """
  @spec from_map(term()) :: {:ok, IR.t()} | {:error, term()}
  def from_map(map) when is_map(map) and not is_struct(map) do
    with :ok <- require_sections(map),
         :ok <- require_version(map),
         :ok <- require_section_shapes(map) do
      ir = %IR{
        version: map["version"],
        ash: build_section(map["ash"], IR.Ash, @ash_fields),
        semantic: build_section(map["semantic"], IR.Semantic, @semantic_fields),
        capability: build_section(map["capability"], IR.Capability, @capability_fields),
        presentation: build_section(map["presentation"], IR.Presentation, @presentation_fields),
        schema: build_section(map["schema"], IR.Schema, @schema_fields)
      }

      with :ok <- validate_facts(ir), do: {:ok, %{ir | digest: digest(to_map(ir))}}
    end
  end

  def from_map(other), do: {:error, {:ir_map_required, other}}

  @doc """
  Types the scalar facts that target projectors read, once, at the decode
  boundary: `ash.resource` (string, atom or nil), `ash.action` and
  `ash.action_type` (string, atom or nil), `presentation.order` (nil or an integer of
  either sign), and `schema.aria` (nil or a map whose `inputs` /
  `fields` facts are nil, a list or a map). A wrong-typed fact is
  `{:error, {:invalid_fact, section, field}}` — never coerced, never raised.

  `from_map/1` runs this over every decoded IR; projectors run it again over
  hand-built IR so both entry paths are total.
  """
  @spec validate_facts(IR.t()) :: :ok | {:error, {:invalid_fact, atom(), atom()}}
  def validate_facts(%IR{} = ir) do
    ash = ir.ash || %IR.Ash{}

    checks = [
      {:ash, :resource, name?(ash.resource)},
      {:ash, :action, name?(ash.action)},
      {:ash, :action_type, name?(ash.action_type)},
      {:presentation, :order, order?((ir.presentation || %IR.Presentation{}).order)},
      {:schema, :aria, aria?((ir.schema || %IR.Schema{}).aria)}
    ]

    case Enum.find(checks, fn {_, _, ok?} -> not ok? end) do
      nil -> :ok
      {section, field, _} -> {:error, {:invalid_fact, section, field}}
    end
  end

  defp name?(value), do: is_binary(value) or (is_atom(value) and not is_boolean(value))
  defp order?(value), do: is_nil(value) or is_integer(value)

  defp aria?(nil), do: true

  defp aria?(aria) when is_map(aria) and not is_struct(aria) do
    Enum.all?(aria, fn {key, value} ->
      key_name = if is_atom(key) or is_binary(key), do: to_string(key)

      key_name not in ["inputs", "fields"] or is_nil(value) or is_list(value) or
        (is_map(value) and not is_struct(value))
    end)
  end

  defp aria?(_), do: false

  @doc """
  Content-addresses a canonical map with the ABI v2 `AshSurface` digest
  canon: SHA-512 over `:erlang.term_to_binary/2` with `[:deterministic]` of
  the canonical term, prefixed with `"sha512:"` as lowercase hex (128 hex
  characters).
  """
  @spec digest(map()) :: String.t()
  def digest(canonical_map) when is_map(canonical_map),
    do: AshSurface.Digest.content_digest_sha512(canonical_map)

  def digest(other), do: raise(ArgumentError, "digest/1 requires a map, got: #{type_label(other)}")

  defp type_label(nil), do: "nil"
  defp type_label(value) when is_boolean(value), do: "boolean"
  defp type_label(value) when is_atom(value), do: "atom"
  defp type_label(value) when is_binary(value), do: "binary"
  defp type_label(value) when is_bitstring(value), do: "bitstring"
  defp type_label(value) when is_integer(value), do: "integer"
  defp type_label(value) when is_float(value), do: "float"
  defp type_label(value) when is_list(value), do: "list"
  defp type_label(value) when is_tuple(value), do: "tuple"
  defp type_label(value) when is_map(value), do: "map"
  defp type_label(value) when is_function(value), do: "function"
  defp type_label(value) when is_pid(value), do: "pid"
  defp type_label(value) when is_port(value), do: "port"
  defp type_label(value) when is_reference(value), do: "reference"
  defp type_label(_other), do: "term"

  defp section_to_map(nil, _module, _fields), do: nil

  defp section_to_map(%module{} = section, module, fields) do
    Map.new(fields, fn field ->
      {field, staged(Map.get(section, String.to_existing_atom(field)))}
    end)
  end

  # Stages a section field value into its JSON-isomorphic form: embedded
  # structs (the declared sub-shapes, or any other struct fact) project to
  # string-keyed field maps; atoms render as their source-alias strings (the
  # "Elixir." alias prefix is stripped, so modules render exactly as inspect/1
  # does); map keys stringify recursively; lists preserve order (list order is
  # semantic content); already-JSON-isomorphic terms pass through unchanged.
  defp staged(value) when is_struct(value), do: value |> Map.from_struct() |> staged()

  defp staged(value) when is_map(value) do
    Map.new(value, fn {key, inner} -> {staged_key(key), staged(inner)} end)
  end

  defp staged(value) when is_atom(value) and not is_boolean(value) and not is_nil(value) do
    value |> Atom.to_string() |> String.replace_prefix("Elixir.", "")
  end

  defp staged(value) when is_list(value), do: Enum.map(value, &staged/1)
  defp staged(value), do: value

  defp staged_key(key) when is_atom(key), do: Atom.to_string(key)
  defp staged_key(key) when is_binary(key), do: key
  defp staged_key(key), do: to_string(key)

  defp require_sections(map) do
    missing = Enum.filter(@section_keys, fn key -> not Map.has_key?(map, key) end)

    if missing == [],
      do: :ok,
      else: {:error, {:missing_ir_sections, Enum.sort(missing)}}
  end

  defp require_version(map) do
    case map do
      %{"version" => version} when not is_binary(version) and not is_nil(version) ->
        {:error, {:version_must_be_string_or_nil, version}}

      _ ->
        :ok
    end
  end

  defp require_section_shapes(map) do
    Enum.find_value(@section_keys, :ok, fn key ->
      case Map.fetch!(map, key) do
        nil -> nil
        value when is_map(value) and not is_struct(value) -> json_isomorphic(key, value)
        value -> {:error, {:section_must_be_map_or_nil, key, value}}
      end
    end)
  end

  # Rebuilds a section struct from its JSON map. Only declared fields are read
  # (unknown fields are forward-tolerantly ignored); a nil/absent field means
  # the struct's declared default — nil-honest at the leaf level too.
  defp build_section(nil, _module, _fields), do: nil

  defp build_section(map, module, fields) when is_map(map) do
    # The section module must be loaded before `String.to_existing_atom/1`:
    # its field atoms only exist once the struct module is (lazily) loaded.
    Code.ensure_loaded!(module)

    # `Map.fetch/2` + an explicit nil guard: a bare `value = Map.get(...)`
    # filter would also drop `false`, breaking to_map(from_map(m)) == m.
    kw =
      for field <- fields,
          {:ok, value} <- [Map.fetch(map, field)],
          not is_nil(value),
          do: {String.to_existing_atom(field), value}

    struct(module, kw)
  end

  # Deep JSON-isomorphism admission: what Jason.encode!/1 can encode and
  # Jason.decode!/1 brings back structurally identical — binary keys only,
  # UTF-8 binaries / numbers / booleans / nil leaves, lists, and maps.
  defp json_isomorphic(section, value) do
    cond do
      is_binary(value) ->
        if String.valid?(value), do: nil, else: {:error, {:not_json_isomorphic, section, value}}

      is_number(value) or is_boolean(value) or is_nil(value) ->
        nil

      is_list(value) ->
        if proper_list?(value),
          do: Enum.find_value(value, nil, &json_isomorphic(section, &1)),
          else: {:error, {:not_json_isomorphic, section, value}}

      is_map(value) and not is_struct(value) ->
        Enum.find_value(value, nil, fn {k, v} ->
          if is_binary(k),
            do: json_isomorphic(section, v),
            else: {:error, {:not_json_isomorphic, section, k}}
        end)

      true ->
        {:error, {:not_json_isomorphic, section, value}}
    end
  end

  defp proper_list?([]), do: true
  defp proper_list?([_ | tail]), do: proper_list?(tail)
  defp proper_list?(_), do: false
end
