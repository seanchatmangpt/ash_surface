defmodule AshSurface.Projector.AodSlab do
  @moduledoc """
  Projects an `AshSurface.IR.Slab` into opcode node rows and seals them.

  Empty records yield the single Dark Cockpit row. Opcode numbers come from
  `AshSurface.Generated.Opcodes` (ggen-projected), resolved at runtime so this
  file compiles when the projection is absent. Option `:sealer` is a 1-arity
  function receiving `%{surface_opcode:, node_rows:}`.
  """
  @behaviour AshSurface.Projector.SlabIR

  alias AshSurface.IR.{Node, Slab, Tree}

  @compile {:no_warn_undefined, [AshSurface.Generated.Opcodes, FmamOtp.Wafer]}

  @opcodes AshSurface.Generated.Opcodes
  @wafer_op 0x0505

  @impl true
  def project(%Slab{} = ir), do: project(ir, [])

  @spec project(Slab.t(), keyword()) :: {:ok, term()} | {:error, term()}
  def project(%Slab{} = ir, opts) do
    sealer = Keyword.get(opts, :sealer, &default_sealer/1)
    rows = ir |> node_rows() |> Enum.map(&row/1)

    sealer.(%{
      surface_opcode: ir.surface_opcode,
      slab: IO.iodata_to_binary(rows),
      row_count: length(rows)
    })
  end

  defp node_rows(%Slab{records: []}) do
    {intent_op, dwell, passkey} = intent(:intent_none)

    [
      %Node{
        idx: 0,
        parent_idx: -1,
        kind_opcode: opcode(:node_canvas_root),
        aria_opcode: opcode(:aria_generic_container),
        style_bitpack: opcode(:style_dead_black),
        intent_opcode: intent_op,
        dwell_floor_ms: dwell,
        passkey_flag: passkey,
        raw_scalar_bytes: <<0::256>>
      }
    ]
  end

  defp node_rows(%Slab{manifest: manifest, records: records}),
    do: Tree.from_manifest(manifest, records)

  defp row(%Node{} = n) do
    AshSurface.Generated.Opcodes.pack_row_64b(
      n.idx,
      n.parent_idx,
      n.kind_opcode,
      n.aria_opcode,
      n.style_bitpack,
      {n.intent_opcode, n.dwell_floor_ms, n.passkey_flag},
      0,
      0,
      digest32(n.raw_scalar_bytes)
    )
  end

  defp digest32(bin) when is_binary(bin) do
    bin |> binary_part(0, min(byte_size(bin), 32)) |> pad32()
  end

  defp digest32(_), do: <<0::256>>

  defp pad32(bin), do: bin <> :binary.copy(<<0>>, 32 - byte_size(bin))

  defp opcode(name) do
    if Code.ensure_loaded?(@opcodes) and function_exported?(@opcodes, name, 0),
      do: opcode_value(name),
      else: 0
  end

  defp intent(name) do
    case opcode(name) do
      {_, _, _} = triple -> triple
      _ -> {0, 0, 0}
    end
  end

  defp opcode_value(:node_canvas_root), do: AshSurface.Generated.Opcodes.node_canvas_root()
  defp opcode_value(:aria_generic_container), do: AshSurface.Generated.Opcodes.aria_generic_container()
  defp opcode_value(:style_dead_black), do: AshSurface.Generated.Opcodes.style_dead_black()
  defp opcode_value(:intent_none), do: AshSurface.Generated.Opcodes.intent_none()
  defp opcode_value(:intent_art14_approve), do: AshSurface.Generated.Opcodes.intent_art14_approve()

  defp default_sealer(payload) do
    if Code.ensure_loaded?(FmamOtp.Wafer),
      do: FmamOtp.Wafer.call_op(@wafer_op, payload),
      else: {:error, :wafer_unavailable}
  end
end
