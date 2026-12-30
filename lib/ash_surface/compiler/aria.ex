# Claim-vs-code correction (gapfix-test-surface-015): this header previously
# claimed `AshSurface.Compiler.IR` and `AshSurface.Compiler.Section` were
# "declared in this file" pending promotion. Neither ever was: this file
# declares only `AshSurface.Compiler.Aria`. The canonical IR slices live in
# lib/ash_surface/compiler/ir.ex and the Section behaviour in
# lib/ash_surface/compiler.ex (v50 integration reconciliation) — the stale
# claim is retracted, not migrated. Note lib/ash_surface/section.ex is the
# distinct `AshSurface.Section` behaviour (v29), not the compiler Section
# (correction detail per gapfix-docs-truth-013).

defmodule AshSurface.Compiler.Aria do
  @moduledoc """
  Accessibility semantics as data: a conservative ARIA contract per action input.

  `build/2` derives, for every input of an action IR schema, an entry with:

    - `"role"` — a conservative role hint from the resolved input type
      (see `role_for_type/1`). Unmapped types get `nil`, never a fabricated role.
    - `"required"` — propagated from `allow_nil?` (`true` exactly when the input
      does not permit nil). No other source invents requiredness.
    - `"label"` — taken from the presentation section's output when one is
      passed in, `nil` otherwise. Presentation never round-trips through guesses.
    - `"describedby"` — a stable element id for the input's descriptive content,
      derived purely from `action_id` + input name, present only when the input
      carries a description; otherwise `nil`.
    - `"target_size"` — optional pointer-target dimensions attached only when
      `presentation` explicitly supplies `:target_size` / `"target_size"`,
      validated fail-closed against the pointer-target floor (see
      `validate_target_size/2` and `target_size_floors/0`).

  This module emits pure data only. It renders nothing: translating these
  contracts into attributes, elements, or components belongs to projectors
  (per the repo doctrine that AshSDUI/live_vue/Expo own rendering).

  The output is a string-keyed map keyed by input name — JSON-serializable and
  deterministic, so the same action always yields byte-identical contracts.
  """

  alias Ash.Info.Manifest.Type
  alias AshSurface.Compiler.IR

  @wcag_22_aa_target_min_px 24
  @house_pointer_target_floor_px 48

  @role_table %{
    string: "textbox",
    ci_string: "textbox",
    boolean: "checkbox",
    enum: "switch",
    integer: "slider"
  }

  @doc "The section name; its output mounts at `schema.aria`."
  @spec name() :: :aria
  def name, do: :aria

  @doc """
  Derives the ARIA contract for every input of `schema`.

  `presentation` may be the presentation section's output: a map keyed by input
  name (atom or string) whose entries may carry a `"label"`/`:label`. A map with
  an `"inputs"`/`:inputs` key holding that keyed map is also accepted. Any other
  shape — including unkeyed structs such as `%IR.Presentation{}` — is refused
  rather than guessed from.

  `opts` accepts `:floor` (`:house` default or `:wcag_22_aa`), validated eagerly
  and applied to any `"target_size"` entries via `validate_target_size/2`.
  """
  @spec build(IR.Schema.t(), map() | nil, keyword()) :: {:ok, map()} | {:error, term()}
  def build(%IR.Schema{} = schema, presentation \\ nil, opts \\ []) do
    with {:ok, action_id} <- action_id(schema.action_id),
         {:ok, _floor_name, _min_px} <- resolve_floor(opts),
         {:ok, presentation} <- normalize_presentation(presentation),
         {:ok, aria} <- build_contracts(List.wrap(schema.inputs), action_id, presentation, opts) do
      {:ok, aria}
    end
  end

  @doc """
  Builds the section output and mounts it at `schema.aria`, returning the schema.
  """
  @spec mount(IR.Schema.t(), map() | nil, keyword()) :: {:ok, IR.Schema.t()} | {:error, term()}
  def mount(%IR.Schema{} = schema, presentation \\ nil, opts \\ []) do
    with {:ok, aria} <- build(schema, presentation, opts) do
      {:ok, %IR.Schema{schema | aria: aria}}
    end
  end

  @doc """
  The conservative type-to-role table, as data:

      string, ci_string -> "textbox" (free text)
      boolean           -> "checkbox" (independent state)
      enum              -> "switch" (fixed, enumerable state set)
      integer           -> "slider" (ordinal numeric input)

  Every other resolved type kind maps to `nil` — a missing hint is honest data;
  an invented one would be a fabrication. An `Ash.Info.Manifest.Type` whose
  `:kind` is `nil`/unknown is treated as unmapped.
  """
  @spec role_for_type(Type.t() | atom() | nil) :: String.t() | nil
  def role_for_type(%Type{kind: kind}) when is_atom(kind), do: Map.get(@role_table, kind)
  def role_for_type(kind) when is_atom(kind), do: Map.get(@role_table, kind)
  def role_for_type(_), do: nil

  @doc """
  The stable `aria-describedby` target id for an input: derived purely from the
  action id and the input name, so the same input of the same action always
  resolves to the same id (and distinct actions never collide). Characters
  outside `[A-Za-z0-9_-]` are folded to `-` so the id is a usable element id.
  """
  @spec describedby_id(String.t() | atom(), atom() | String.t()) :: String.t()
  def describedby_id(action_id, input_name) do
    "#{slugify(action_id)}-#{slugify(input_name)}-description"
  end

  @doc """
  Returns the WCAG 2.2 AA minimum pointer-target size (`24` px) and the house
  pointer-target floor (`48` px) as deterministic data.
  """
  @spec target_size_floors() :: %{String.t() => pos_integer()}
  def target_size_floors do
    %{
      "wcag_22_aa_min_px" => @wcag_22_aa_target_min_px,
      "house_floor_px" => @house_pointer_target_floor_px
    }
  end

  @doc """
  Validates pointer-target dimensions (`width` and `height` in CSS pixels)
  against `:wcag_22_aa` (`24` px) or `:house` (`48` px, default).
  """
  @spec validate_target_size(map(), keyword()) :: {:ok, map()} | {:error, term()}
  def validate_target_size(size, opts \\ [])

  def validate_target_size(size, opts) when is_map(size) do
    with {:ok, floor_name, min_px} <- resolve_floor(opts),
         {:ok, width, height} <- extract_dimensions(size) do
      meets_wcag_22_aa =
        width >= @wcag_22_aa_target_min_px and height >= @wcag_22_aa_target_min_px

      meets_house_floor =
        width >= @house_pointer_target_floor_px and height >= @house_pointer_target_floor_px

      summary = %{
        "width" => width,
        "height" => height,
        "wcag_22_aa_min_px" => @wcag_22_aa_target_min_px,
        "house_floor_px" => @house_pointer_target_floor_px,
        "meets_wcag_22_aa" => meets_wcag_22_aa,
        "meets_house_floor" => meets_house_floor
      }

      if width >= min_px and height >= min_px do
        {:ok, summary}
      else
        detail =
          summary
          |> Map.put("floor", Atom.to_string(floor_name))
          |> Map.put("required_min_px", min_px)

        {:error, {:target_size_below_floor, detail}}
      end
    end
  end

  def validate_target_size(other, _opts), do: {:error, {:invalid_target_size, other}}

  defp build_contracts(inputs, action_id, presentation, opts) do
    Enum.reduce_while(inputs, {:ok, %{}}, fn raw_input, {:ok, acc} ->
      input = to_input(raw_input)

      case contract(input, action_id, presentation, opts) do
        {:ok, entry} -> {:cont, {:ok, Map.put(acc, to_string(input.name), entry)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp contract(input, action_id, presentation, opts) do
    base = %{
      "role" => role_for_type(input.type),
      "required" => input.allow_nil? == false,
      "label" => presentation_label(presentation, input.name),
      "describedby" =>
        if is_binary(input.description) and input.description != "" do
          describedby_id(action_id, input.name)
        else
          nil
        end
    }

    case presentation_target_size(presentation, input.name) do
      :absent ->
        {:ok, base}

      {:ok, target_size} ->
        case validate_target_size(target_size, opts) do
          {:ok, validated} ->
            {:ok, Map.put(base, "target_size", validated)}

          {:error, {:target_size_below_floor, detail}} ->
            {:error, {:target_size_below_floor, Map.put(detail, "input", to_string(input.name))}}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  defp to_input(input) do
    %IR.Input{
      name: Map.get(input, :name),
      type: Map.get(input, :type),
      allow_nil?: Map.get(input, :allow_nil?),
      description: Map.get(input, :description)
    }
  end

  defp action_id(action_id) when is_binary(action_id), do: {:ok, action_id}

  defp action_id(action_id) when is_atom(action_id) and not is_nil(action_id),
    do: {:ok, to_string(action_id)}

  defp action_id(_), do: {:error, :missing_action_id}

  defp normalize_presentation(nil), do: {:ok, %{}}

  defp normalize_presentation(%IR.Presentation{} = presentation),
    do: {:error, {:invalid_presentation, presentation}}

  defp normalize_presentation(presentation)
       when is_map(presentation) and not is_struct(presentation) do
    case fetch_present_key(presentation, :inputs, "inputs") do
      :error ->
        {:ok, normalize_keys(presentation)}

      {:ok, nil} ->
        {:ok, normalize_keys(presentation)}

      {:ok, inputs} when is_map(inputs) and not is_struct(inputs) ->
        {:ok, normalize_keys(inputs)}

      _ ->
        {:error, {:invalid_presentation, presentation}}
    end
  end

  defp normalize_presentation(other), do: {:error, {:invalid_presentation, other}}

  defp normalize_keys(map) do
    Map.new(map, fn {key, value} -> {to_string(key), value} end)
  end

  defp presentation_label(presentation, name) do
    case Map.get(presentation, to_string(name)) do
      entry when is_map(entry) ->
        case fetch_present_key(entry, :label, "label") do
          {:ok, label} when is_binary(label) -> label
          _ -> nil
        end

      label when is_binary(label) ->
        label

      _ ->
        nil
    end
  end

  defp presentation_target_size(presentation, name) do
    case Map.get(presentation, to_string(name)) do
      entry when is_map(entry) ->
        case fetch_present_key(entry, :target_size, "target_size") do
          {:ok, nil} -> :absent
          {:ok, target_size} -> {:ok, target_size}
          :error -> :absent
        end

      _ ->
        :absent
    end
  end

  defp resolve_floor(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      case Keyword.get(opts, :floor, :house) do
        :house -> {:ok, :house, @house_pointer_target_floor_px}
        :wcag_22_aa -> {:ok, :wcag_22_aa, @wcag_22_aa_target_min_px}
        other -> {:error, {:invalid_target_size_floor, other}}
      end
    else
      {:error, {:invalid_target_size_opts, opts}}
    end
  end

  defp resolve_floor(other), do: {:error, {:invalid_target_size_opts, other}}

  defp extract_dimensions(size) do
    case {fetch_present_key(size, :width, "width"), fetch_present_key(size, :height, "height")} do
      {{:ok, width}, {:ok, height}}
      when is_number(width) and width >= 0 and is_number(height) and height >= 0 ->
        {:ok, width, height}

      _invalid ->
        {:error, {:invalid_target_size, size}}
    end
  end

  defp fetch_present_key(map, atom_key, string_key) do
    case Map.fetch(map, atom_key) do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(map, string_key)
    end
  end

  defp slugify(value) do
    value
    |> to_string()
    |> String.replace(~r/[^A-Za-z0-9_-]/, "-")
  end
end
