# Ash admin-pattern human projection: structure maps as DATA, no Phoenix dependency.
#
# Locally declared until admitted as their own files (this projector is the only
# consumer today; move verbatim when promoted):
#   - `AshSurface.IR`           (canonical shape of lib/ash_surface/ir.ex)
#   - `AshSurface.Projector.IR` (behaviour of lib/ash_surface/projector/ir.ex)

defmodule AshSurface.Projectors.LiveView do
  @moduledoc """
  Ash admin-pattern human projection as DATA (no Phoenix dependency).

  `project_ir/2` folds a list of IRs (or a single IR) into deterministic
  navigation / table / form / relationship structure maps:

    - navigation groups from `presentation.group` (default `"Resources"`),
      ordered by `presentation.order`;
    - table columns from `schema.input` of the resource's primary read IR;
    - form fields from `schema.input` of create/update IRs, with widgets from
      `presentation.widget`;
    - relationships from `semantic.predicates["relationships"]` when the
      semantic section carries predicates as a map; the compiler's list form
      (flat predicate IRIs) declares no relationships;
    - one action control per IR, gated by `capability.authority_required`.
      Controls are INTENT references (`surface_action_id`), never direct calls.

  Every section but `ash` may be `nil` (compiled IR carries `nil` for a
  section no delegating owner admitted); a nil section reads as all-UNKNOWN
  facts, never as a crash.

  Every collection is explicitly ordered (order, then name/id) so the
  projection is byte-stable under input permutation.
  """

  # Declares the single projector contract; it admits %AshSurface.IR{} structs
  # and refuses every other input kind with a typed error.
  @behaviour AshSurface.Projector.IR

  @default_group "Resources"
  @default_order 0
  @form_action_types ["create", "update"]

  @type_widgets %{
    "string" => "text",
    "uuid" => "text",
    "integer" => "number",
    "float" => "number",
    "decimal" => "number",
    "boolean" => "toggle",
    "date" => "date",
    "datetime" => "datetime",
    "utc_datetime" => "datetime"
  }

  # The projector's public entry (three clauses below): a single IR folds as
  # a one-element collection, a list folds as given, anything else is refused.
  @impl true
  @spec project_ir(AshSurface.Projector.IR.input(), keyword()) ::
          {:ok, map(), map()} | {:error, term()}
  def project_ir(%AshSurface.IR{} = ir, opts), do: project_ir([ir], opts)

  def project_ir(irs, _opts) when is_list(irs) do
    with :ok <- validate_irs(irs),
         :ok <- validate_versions(irs) do
      {:ok, view(irs), meta(irs)}
    end
  end

  def project_ir(other, _opts), do: {:error, {:not_ir_input, other}}

  ## Projection

  defp view(irs) do
    by_resource =
      irs
      |> Enum.group_by(&resource_name/1)
      |> Enum.map(fn {name, resource_irs} -> {name, resource_block(name, resource_irs)} end)
      |> Map.new()

    %{
      "kind" => "ash_admin",
      "ir_version" => hd(irs).version,
      "digest" => view_digest(irs),
      "navigation" => navigation(by_resource),
      "resources" => by_resource
    }
  end

  defp meta(irs) do
    by_resource = Enum.group_by(irs, &resource_name/1)

    group_count =
      by_resource
      |> Enum.map(fn {_name, resource_irs} ->
        resource_irs |> representative() |> presentation_group()
      end)
      |> MapSet.new()
      |> MapSet.size()

    %{
      "projector" => "AshSurface.Projectors.LiveView",
      "resource_count" => map_size(by_resource),
      "group_count" => group_count,
      "action_count" => length(irs)
    }
  end

  ## Per-resource structure

  defp resource_block(name, resource_irs) do
    rep = representative(resource_irs)
    ordered = ordered_irs(resource_irs)

    %{
      "resource" => name,
      "label" => presentation_label(rep) || name,
      "group" => presentation_group(rep),
      "order" => effective_order(rep),
      "table" => table(ordered),
      "forms" => forms(ordered),
      "relationships" => relationships(ordered),
      "actions" => Enum.map(ordered, &action_control/1)
    }
  end

  defp table(ordered) do
    case Enum.find(ordered, &(&1.ash.action_type |> to_string() == "read")) do
      nil ->
        %{"surface_action_id" => nil, "format" => nil, "columns" => []}

      read ->
        %{
          "surface_action_id" => surface_action_id(read),
          "format" => presentation(read).format,
          "columns" => columns(read)
        }
    end
  end

  defp columns(%AshSurface.IR{} = ir) do
    schema(ir).input
    |> input_fields()
    |> Enum.map(fn {name, type, required} ->
      %{"name" => name, "type" => type, "required" => required}
    end)
    |> Enum.sort_by(& &1["name"])
  end

  defp forms(ordered) do
    ordered
    |> Stream.filter(&(to_string(&1.ash.action_type) in @form_action_types))
    |> Enum.map(fn ir ->
      %{
        "surface_action_id" => surface_action_id(ir),
        "action" => action_name(ir),
        "action_type" => ir.ash.action_type |> to_string(),
        "label" => presentation_label(ir),
        "order" => effective_order(ir),
        "format" => presentation(ir).format,
        "fields" => form_fields(ir)
      }
    end)
  end

  defp form_fields(%AshSurface.IR{} = ir) do
    widget = presentation(ir).widget

    schema(ir).input
    |> input_fields()
    |> Enum.map(fn {name, type, required} ->
      %{
        "name" => name,
        "type" => type,
        "required" => required,
        "widget" => widget_for(widget, name, type)
      }
    end)
    |> Enum.sort_by(& &1["name"])
  end

  defp widget_for(widget, name, type) when is_map(widget) do
    key = to_string(name)

    case Map.fetch(widget, key) do
      {:ok, value} ->
        value

      :error ->
        case fetch_existing_atom(widget, key) do
          {:ok, value} -> value
          :error -> default_widget(type)
        end
    end
  end

  defp fetch_existing_atom(map, key) do
    Map.fetch(map, String.to_existing_atom(key))
  rescue
    ArgumentError -> :error
  end

  # Nil (zero-config) must reach the type-derived default. It cannot share the
  # binary/atom clause: `is_atom(nil)` is true, which would render every
  # undeclared widget as `to_string(nil)` == "" and leave @type_widgets dead
  # for the most common case. Surfaced by live_view_states_test.exs (045).
  defp widget_for(nil, _name, type), do: default_widget(type)

  defp widget_for(widget, _name, _type)
       when (is_binary(widget) or is_atom(widget)) and not is_boolean(widget),
       do: to_string(widget)

  defp widget_for(_widget, _name, type), do: default_widget(type)

  defp default_widget(type), do: Map.get(@type_widgets, type, "text")

  defp relationships(ordered) do
    {rels, _} =
      Enum.reduce(ordered, {[], MapSet.new()}, fn ir, {acc, seen} ->
        Enum.reduce(declared_relationships(ir), {acc, seen}, fn rel, {acc, seen} ->
          key = {rel["name"], rel["destination"]}

          if MapSet.member?(seen, key) do
            {acc, seen}
          else
            {acc ++ [relationship(rel, ir)], MapSet.put(seen, key)}
          end
        end)
      end)

    rels
  end

  defp relationship(rel, %AshSurface.IR{} = ir) do
    %{
      "name" => rel["name"],
      "destination" => rel["destination"],
      "cardinality" => rel["cardinality"],
      "surface_action_id" => surface_action_id(ir)
    }
  end

  defp action_control(%AshSurface.IR{} = ir) do
    id = surface_action_id(ir)

    %{
      authority_required: authority_required,
      receipt_required: receipt_required
    } = capability = capability(ir)

    gated = authority_required != false

    authority_gate =
      case authority_required do
        true -> "REQUIRED"
        false -> "NOT_REQUIRED"
        nil -> "UNKNOWN"
      end

    %{
      "surface_action_id" => id,
      "action" => action_name(ir),
      "action_type" => ir.ash.action_type |> to_string(),
      "label" => presentation_label(ir),
      "order" => effective_order(ir),
      "consequence_class" => capability.consequence_class,
      "authority_required" => authority_required,
      "receipt_required" => receipt_required,
      # INTENT target only: no module, function, or route-to-code reference.
      "control" => %{
        "kind" => "intent",
        "intent_target" => id,
        "gated" => gated,
        "authority_gate" => authority_gate
      }
    }
  end

  ## Navigation

  defp navigation(by_resource) do
    groups =
      by_resource
      |> Enum.map(fn {_name, block} -> block end)
      |> Enum.group_by(& &1["group"])
      |> Enum.map(fn {group, blocks} ->
        resources =
          blocks
          |> Enum.sort_by(&{&1["order"], &1["resource"]})
          |> Enum.map(fn block ->
            %{
              "resource" => block["resource"],
              "label" => block["label"],
              "path" => nav_path(block["resource"]),
              "order" => block["order"]
            }
          end)

        %{
          "group" => group,
          "order" => blocks |> Enum.map(& &1["order"]) |> Enum.min(),
          "resources" => resources
        }
      end)
      |> Enum.sort_by(&{&1["order"], &1["group"]})

    %{"groups" => groups}
  end

  ## IR accessors (nil-safe: sub-structs default to empty facts)

  # Compiled IR honestly carries `nil` for a section no delegating owner
  # admitted (no R2RML mapping -> `semantic: nil`; no AshA2A extension ->
  # `capability: nil`). Every read of the presentation, capability, semantic
  # and schema sections goes through these accessors, mirroring
  # `AshSurface.Projector.IREntry.describe/1`: a nil section reads as the
  # empty struct (all facts UNKNOWN), never as a crash.
  defp presentation(%AshSurface.IR{presentation: nil}), do: %AshSurface.IR.Presentation{}
  defp presentation(%AshSurface.IR{presentation: presentation}), do: presentation

  defp capability(%AshSurface.IR{capability: nil}), do: %AshSurface.IR.Capability{}
  defp capability(%AshSurface.IR{capability: capability}), do: capability

  defp semantic(%AshSurface.IR{semantic: nil}), do: %AshSurface.IR.Semantic{}
  defp semantic(%AshSurface.IR{semantic: semantic}), do: semantic

  defp schema(%AshSurface.IR{schema: nil}), do: %AshSurface.IR.Schema{}
  defp schema(%AshSurface.IR{schema: schema}), do: schema

  defp representative(resource_irs) do
    Enum.min_by(resource_irs, &{effective_order(&1), surface_action_id(&1)})
  end

  defp ordered_irs(resource_irs),
    do: Enum.sort_by(resource_irs, &{effective_order(&1), surface_action_id(&1)})

  defp effective_order(%AshSurface.IR{} = ir),
    do: presentation(ir).order || @default_order

  defp presentation_group(%AshSurface.IR{} = ir),
    do: presentation(ir).group || @default_group

  defp presentation_label(%AshSurface.IR{} = ir), do: presentation(ir).label

  defp action_name(%AshSurface.IR{} = ir), do: to_string(ir.ash.action)

  defp resource_name(%AshSurface.IR{} = ir), do: module_name(ir.ash.resource)

  defp surface_action_id(%AshSurface.IR{} = ir),
    do: to_string(resource_name(ir)) <> "#" <> to_string(action_name(ir))

  defp module_name(nil), do: ""

  defp module_name(module) when is_atom(module),
    do: module |> Atom.to_string() |> String.replace_prefix("Elixir.", "")

  defp module_name(name) when is_binary(name), do: name

  defp input_fields(nil), do: []

  defp input_fields(input) when is_map(input) do
    Enum.map(input, fn {name, spec} ->
      {to_string(name), field_type(spec), field_required(spec)}
    end)
  end

  defp field_type(%{"type" => %{"kind" => kind}}), do: scalar_type(kind)
  defp field_type(%{type: %{kind: kind}}), do: scalar_type(kind)
  defp field_type(%{"type" => type}), do: scalar_type(type)
  defp field_type(%{type: type}), do: scalar_type(type)
  defp field_type(type), do: scalar_type(type)

  defp scalar_type(type)
       when is_binary(type) or (is_atom(type) and not is_nil(type) and not is_boolean(type)),
       do: to_string(type)

  defp scalar_type(_), do: nil

  defp field_required(%{"required" => required}) when is_boolean(required), do: required
  defp field_required(%{required: required}) when is_boolean(required), do: required

  # The compiler's schema section carries `allow_nil?` (Ash attribute
  # semantics) or `allow_nil` (manifest JSON): not-allow-nil is exactly required.
  defp field_required(%{"allow_nil?" => false}), do: true
  defp field_required(%{allow_nil?: false}), do: true
  defp field_required(%{"allow_nil" => false}), do: true
  defp field_required(%{allow_nil: false}), do: true

  defp field_required(_), do: false

  defp declared_relationships(%AshSurface.IR{} = ir) do
    ir |> semantic() |> Map.get(:predicates) |> relationship_facts()
  end

  # Relationships are read ONLY from the map predicate shape
  # (`%{"relationships" => [...]}`), which a delegating author states
  # explicitly. The compiler's R2RML-delegated semantic section carries
  # `predicates` as a flat LIST of predicate IRIs (datatype-property then
  # object-property IRIs, `AshSurface.Compiler.Semantic.predicates/1`): the
  # list carries neither a relationship name nor a destination resource, so
  # no relationship can be read out of it, and re-reading the R2RML mapping
  # here would be a second discovery. A list therefore declares NO
  # relationships (honest UNKNOWN), as does `nil`.
  defp relationship_facts(predicates) when is_map(predicates) do
    case fetch_relationships(predicates) do
      {:ok, rels} when is_list(rels) -> rels
      _ -> []
    end
  end

  defp relationship_facts(_list_or_nil), do: []

  defp fetch_relationships(predicates) when is_map(predicates) do
    case Map.fetch(predicates, "relationships") do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(predicates, :relationships)
    end
  end

  defp nav_path(resource_name) when is_binary(resource_name) do
    "/" <> (resource_name |> String.replace(~r/[^a-zA-Z0-9]+/, "-") |> String.downcase())
  end

  ## Digest (byte-stable under input permutation)

  defp view_digest(irs) do
    entries =
      irs |> Enum.map(&{surface_action_id(&1), &1.digest}) |> Enum.sort()

    AshSurface.Digest.deterministic_term_digest_sha512({hd(irs).version, entries})
  end

  ## Validation (fail-closed)

  defp validate_irs(irs) do
    Enum.reduce_while(irs, :ok, fn
      %AshSurface.IR{} = ir, :ok ->
        with :ok <- validate_ash(ir),
             :ok <- AshSurface.IR.Codec.validate_facts(ir),
             :ok <- validate_relationships(ir),
             nil <- malformed_relationship(ir) do
          {:cont, :ok}
        else
          {:error, _} = error -> {:halt, error}
          entry -> {:halt, {:error, {:malformed_relationship, entry}}}
        end

      other, :ok ->
        {:halt, {:error, {:not_an_ir, other}}}
    end)
  end

  defp validate_ash(%AshSurface.IR{ash: nil}), do: {:error, {:missing_section, :ash}}
  defp validate_ash(%AshSurface.IR{ash: ash}) when is_map(ash), do: :ok
  defp validate_ash(%AshSurface.IR{ash: _other}), do: {:error, {:invalid_fact, :ash, :section}}

  defp validate_relationships(%AshSurface.IR{} = ir) do
    case semantic(ir).predicates do
      predicates when is_map(predicates) ->
        case fetch_relationships(predicates) do
          {:ok, rels} when not is_list(rels) and not is_nil(rels) ->
            {:error, {:malformed_relationships, rels}}

          _ ->
            :ok
        end

      _ ->
        :ok
    end
  end

  defp malformed_relationship(%AshSurface.IR{} = ir) do
    ir
    |> declared_relationships()
    |> Enum.find(fn rel ->
      not (is_map(rel) and is_binary(rel["name"]) and rel["name"] != "" and
             is_binary(rel["destination"]) and rel["destination"] != "")
    end)
  end

  defp validate_versions(irs) do
    versions = irs |> Enum.map(& &1.version) |> Enum.uniq() |> Enum.sort()

    case versions do
      [_] -> :ok
      many -> {:error, {:ir_version_conflict, many}}
    end
  end
end
