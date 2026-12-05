defmodule AshSurface.Projectors.ARIAAtomicWriteTest do
  use ExUnit.Case, async: true

  alias AshSurface.Projectors.ARIA

  @moduletag :tmp_dir

  defp ir do
    %AshSurface.IR{
      ash: %AshSurface.IR.Ash{resource: "Help.Ticket", action: "read", action_type: :read}
    }
  end

  test "emits the contract and leaves only the final file", %{tmp_dir: dir} do
    target = Path.join(dir, "out")

    assert {:ok, contract, %{emitted: "ash_surface_aria.json"}} =
             ARIA.project_ir(ir(), target_dir: target)

    assert File.ls!(target) == ["ash_surface_aria.json"]
    assert File.read!(Path.join(target, "ash_surface_aria.json")) == ARIA.to_json(contract)
  end

  test "overwrites an existing file whole, with no temp leftovers", %{tmp_dir: dir} do
    path = Path.join(dir, "ash_surface_aria.json")
    File.write!(path, "stale")
    assert {:ok, contract, _} = ARIA.project_ir(ir(), target_dir: dir)
    assert File.read!(path) == ARIA.to_json(contract)
    assert File.ls!(dir) == ["ash_surface_aria.json"]
  end
end
