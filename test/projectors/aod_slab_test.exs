defmodule AshSurface.Projectors.AodSlabTest do
  use ExUnit.Case, async: true

  alias AshSurface.IR.Slab
  alias AshSurface.Projector.AodSlab

  @opcodes AshSurface.Generated.Opcodes
  @codegen_missing not Code.ensure_loaded?(@opcodes)
  @skip_msg "[SKIP] AshSurface.Generated.Opcodes absent (run ggen sync); pack_row_64b unavailable"

  # Sealer receives %{surface_opcode:, slab: binary, row_count: n}
  defp identity_sealer, do: fn payload -> {:ok, payload} end

  defp slab(records), do: %Slab{surface_opcode: 0x0001, records: records}

  defp skip_if_no_codegen(_ctx) do
    if @codegen_missing, do: IO.puts(@skip_msg)
    :ok
  end

  describe "codegen-dependent" do
    setup :skip_if_no_codegen

    @tag skip: if(@codegen_missing, do: @skip_msg, else: false)
    test "art14 approve intent yields passkey byte 1 and dwell 5000" do
      {intent_op, dwell, passkey} = @opcodes.intent_art14_approve()

      records = [
        %{intent_opcode: intent_op, dwell_floor_ms: dwell, passkey_flag: passkey}
      ]

      assert {:ok, %{slab: bin}} = AodSlab.project(slab(records), sealer: identity_sealer())

      # row 1 is the record (row 0 is the manifest root)
      <<_root::binary-size(64), row::binary-size(64), _::binary>> = bin

      <<_::binary-size(16), dwell_bytes::little-unsigned-32, passkey_byte::unsigned-8, _::binary>> =
        row

      assert dwell_bytes == 5000
      assert passkey_byte == 1
      assert binary_part(row, 20, 1) == <<1>>
    end

    @tag skip: if(@codegen_missing, do: @skip_msg, else: false)
    test "empty records yield exactly one 64-byte canvas_root row" do
      assert {:ok, %{surface_opcode: 0x0001, slab: bin, row_count: 1}} =
               AodSlab.project(slab([]), sealer: identity_sealer())

      assert byte_size(bin) == 64
      <<node_idx::little-signed-32, parent::little-signed-32, _rest::binary>> = bin
      assert node_idx == 0
      assert parent == -1
    end

    @tag skip: if(@codegen_missing, do: @skip_msg, else: false)
    test "populated records yield flat pre-order tree with earlier parents" do
      records = [%{children: [%{}, %{}]}, %{}]

      assert {:ok, %{slab: bin, row_count: n}} =
               AodSlab.project(slab(records), sealer: identity_sealer())

      assert n == 5
      assert byte_size(bin) == 64 * n

      rows = for <<row::binary-size(64) <- bin>>, do: row
      assert length(rows) == n

      rows
      |> Enum.with_index()
      |> Enum.each(fn {<<idx::little-signed-32, parent::little-signed-32, _::binary>>, i} ->
        assert idx == i

        if i == 0 do
          assert parent == -1
        else
          assert parent >= 0 and parent < i
        end
      end)
    end
  end

  test "default sealer is :wafer_unavailable when FmamOtp.Wafer is not loaded" do
    cond do
      Code.ensure_loaded?(FmamOtp.Wafer) ->
        IO.puts("[SKIP] FmamOtp.Wafer present; :wafer_unavailable path not reachable")

      @codegen_missing ->
        IO.puts(@skip_msg)

      true ->
        # 6 empty records + root = 7 rows = 448 bytes (>= 416)
        assert {:error, :wafer_unavailable} = AodSlab.project(slab(List.duplicate(%{}, 6)))
    end
  end

  test "default sealer refuses a slab shorter than 416 bytes" do
    assert {:error, {:witness_too_short, 0}} = AodSlab.default_sealer(%{slab: <<>>})

    assert {:error, {:witness_too_short, 415}} =
             AodSlab.default_sealer(%{slab: :binary.copy(<<0>>, 415)})
  end

  test "default sealer passes the length check at exactly 416 bytes" do
    result = AodSlab.default_sealer(%{slab: :binary.copy(<<0>>, 416)})
    refute match?({:error, {:witness_too_short, _}}, result)
  end

  @tag skip: if(@codegen_missing, do: @skip_msg, else: false)
  test "project/1 with a single-row slab surfaces witness_too_short" do
    assert {:error, {:witness_too_short, 64}} = AodSlab.project(slab([]))
  end

  test "oversized raw_scalar_bytes is refused, not truncated" do
    records = [%{raw_scalar_bytes: :binary.copy(<<7>>, 33)}]

    assert_raise ArgumentError, fn ->
      AodSlab.project(slab(records), sealer: identity_sealer())
    end
  end

  test "scalar_tag and scalar_u64 are packed at offsets 21 and 24" do
    records = [%{scalar_tag: 0xAB, scalar_u64: 0x0102030405060708}]
    assert {:ok, %{slab: bin}} = AodSlab.project(slab(records), sealer: identity_sealer())
    <<_root::binary-size(64), row::binary-size(64)>> = bin
    assert binary_part(row, 21, 1) == <<0xAB>>
    assert binary_part(row, 22, 2) == <<0, 0>>
    assert binary_part(row, 24, 8) == <<8, 7, 6, 5, 4, 3, 2, 1>>
  end

  test "scalar-less nodes keep zero scalar bytes (row bytes unchanged)" do
    assert {:ok, %{slab: bin}} = AodSlab.project(slab([%{}]), sealer: identity_sealer())
    <<_root::binary-size(64), row::binary-size(64)>> = bin
    assert binary_part(row, 21, 1) == <<0>>
    assert binary_part(row, 24, 8) == <<0::64>>
    assert row == @opcodes.pack_row_64b(1, 0, 0, 0, 0, {0, 0, 0}, 0, 0, <<0::256>>)
  end

  test "out-of-range scalars are refused" do
    for rec <- [
          %{scalar_tag: 256},
          %{scalar_tag: -1},
          %{scalar_tag: "x"},
          %{scalar_u64: -1},
          %{scalar_u64: 0x10000000000000000},
          %{scalar_u64: 1.0}
        ] do
      assert_raise ArgumentError, fn ->
        AodSlab.project(slab([rec]), sealer: identity_sealer())
      end
    end
  end

  test "lib/ash_surface contains no markup tokens" do
    tokens = ["<!DOCTYPE", "<html", "<body", "<div", "<form", "<style", ~s(~H""")]
    root = Path.expand("../../lib/ash_surface", __DIR__)
    files = Path.wildcard(Path.join(root, "**/*.ex"))
    assert files != []

    hits =
      for f <- files,
          t <- tokens,
          String.contains?(File.read!(f), t),
          do: {Path.relative_to(f, root), t}

    assert hits == []
  end
end
