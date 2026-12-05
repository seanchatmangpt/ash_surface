defmodule AshSurface.GeneratedOpcodesDriftCourtTest do
  use ExUnit.Case, async: true

  @opcodes AshSurface.Generated.Opcodes
  @ttl Path.expand("../ontology/surface_wai_aria.ttl", __DIR__)

  # Matches: surf:constName "NAME" ; surf:opcode N   (same statement line)
  @pair ~r/surf:constName\s+"([A-Z0-9_]+)"\s*;\s*surf:opcode\s+(\d+)/

  defp ttl_pairs do
    @ttl
    |> File.read!()
    |> then(&Regex.scan(@pair, &1))
    |> Enum.map(fn [_, name, op] -> {String.downcase(name), String.to_integer(op)} end)
  end

  test "every ttl constName/opcode pair equals the generated function value" do
    unless Code.ensure_loaded?(@opcodes) do
      flunk(
        "AshSurface.Generated.Opcodes not loaded; run ggen sync (drift court cannot pass vacuously)"
      )
    end

    pairs = ttl_pairs()
    assert pairs != [], "no constName/opcode pairs parsed from #{@ttl}"

    for {name, expected} <- pairs do
      fun = String.to_atom(name)

      assert function_exported?(@opcodes, fun, 0),
             "generated module lacks #{name}/0 declared in ontology"

      got =
        case apply(@opcodes, fun, []) do
          {opcode, _dwell, _passkey} -> opcode
          v -> v
        end

      assert got == expected,
             "drift: #{name} ontology=#{expected} generated=#{inspect(got)}"
    end
  end
end
