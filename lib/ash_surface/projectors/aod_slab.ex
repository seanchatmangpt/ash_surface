defmodule AshSurface.Projector.AodSlab do
  @moduledoc """
  Projects an `AshSurface.IR.Slab` into opcode node rows and seals them.

  Empty records yield the single Dark Cockpit row. Opcode numbers come from
  `AshSurface.Generated.Opcodes` (ggen-projected); a missing projection or
  opcode raises, never degrades to 0.

  `scalar_tag` (integer 0..255) and `scalar_u64` (integer 0..2^64-1) are packed
  from the node at row offsets 21 and 24; out-of-range or non-integer values
  raise. `raw_scalar_bytes` (at most 32 bytes, zero-padded; longer or
  non-binary input raises) is packed into digest_32. Defaults (0, 0) leave
  the row bytes identical to scalar-less rows.

  Option `:sealer` is a 1-arity function receiving
  `%{surface_opcode:, slab: binary, row_count:}`. The default sealer sends the
  raw slab bytes (not the map) to wafer op 0x0505, after asserting the slab
  is at least 416 bytes; shorter slabs return `{:error, {:witness_too_short, n}}`.
  """
  @behaviour AshSurface.Projector.SlabIR

  alias AshSurface.Generated.Opcodes
  alias AshSurface.IR.{Node, Slab, Tree}

  @compile {:no_warn_undefined, [FmamOtp.Wafer]}

  @wafer_op 0x0505
  @min_witness_bytes 416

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
        kind_opcode: Opcodes.node_canvas_root(),
        aria_opcode: Opcodes.aria_generic_container(),
        style_bitpack: Opcodes.style_dead_black(),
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
    Opcodes.pack_row_64b(
      n.idx,
      n.parent_idx,
      n.kind_opcode,
      n.aria_opcode,
      n.style_bitpack,
      {n.intent_opcode, n.dwell_floor_ms, n.passkey_flag},
      tag8(n.scalar_tag),
      u64(n.scalar_u64),
      digest32(n.raw_scalar_bytes)
    )
  end

  defp tag8(v) when is_integer(v) and v >= 0 and v <= 255, do: v

  defp tag8(other),
    do: raise(ArgumentError, "scalar_tag must be an integer 0..255, got: " <> type_label(other))

  defp u64(v) when is_integer(v) and v >= 0 and v <= 0xFFFFFFFFFFFFFFFF, do: v

  defp u64(other),
    do: raise(ArgumentError, "scalar_u64 must be an integer 0..2^64-1, got: " <> type_label(other))

  defp digest32(bin) when is_binary(bin) and byte_size(bin) <= 32, do: pad32(bin)

  defp digest32(other) when is_binary(other) do
    raise ArgumentError,
          "raw_scalar_bytes must be a binary of at most 32 bytes, got: binary of #{byte_size(other)} bytes"
  end

  defp digest32(other) do
    raise ArgumentError,
          "raw_scalar_bytes must be a binary of at most 32 bytes, got: " <> type_label(other)
  end

  defp type_label(v) when is_nil(v), do: "nil"
  defp type_label(v) when is_boolean(v), do: "boolean"
  defp type_label(v) when is_atom(v), do: "atom"
  defp type_label(v) when is_integer(v), do: "integer"
  defp type_label(v) when is_float(v), do: "float"
  defp type_label(v) when is_binary(v), do: "binary"
  defp type_label(v) when is_bitstring(v), do: "bitstring"
  defp type_label(v) when is_list(v), do: "list"
  defp type_label(v) when is_tuple(v), do: "tuple"
  defp type_label(v) when is_struct(v), do: "struct"
  defp type_label(v) when is_map(v), do: "map"
  defp type_label(v) when is_function(v), do: "function"
  defp type_label(v) when is_pid(v), do: "pid"
  defp type_label(v) when is_port(v), do: "port"
  defp type_label(v) when is_reference(v), do: "reference"
  defp type_label(_other), do: "term"

  defp pad32(bin), do: bin <> :binary.copy(<<0>>, 32 - byte_size(bin))

  defp intent(:intent_none), do: Opcodes.intent_none()

  @doc false
  @spec default_sealer(%{slab: binary()}) :: {:ok, term()} | {:error, term()}
  def default_sealer(%{slab: slab}) when is_binary(slab) and byte_size(slab) < @min_witness_bytes,
    do: {:error, {:witness_too_short, byte_size(slab)}}

  def default_sealer(%{slab: slab}) when is_binary(slab) do
    if Code.ensure_loaded?(FmamOtp.Wafer),
      do: FmamOtp.Wafer.call_op(@wafer_op, slab),
      else: {:error, :wafer_unavailable}
  end
end
