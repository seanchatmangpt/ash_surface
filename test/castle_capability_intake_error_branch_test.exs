defmodule AshSurface.CastleCapabilityIntakeErrorBranchTest do
  use ExUnit.Case, async: true

  alias AshSurface.CastleCapabilityIntake

  @unknown {:error, :unknown_castle_surface_donor}

  test "unknown repository returns the exact typed error" do
    assert CastleCapabilityIntake.fetch("seanchatmangpt/does_not_exist") == @unknown
  end

  test "empty, malformed and case-variant repository strings are unknown" do
    for bad <- ["", " ", "ash_expo", "seanchatmangpt/ash_expo ", "SeanChatmanGPT/ash_expo"] do
      assert CastleCapabilityIntake.fetch(bad) == @unknown
    end
  end

  test "non-binary input has no matching clause" do
    assert_raise FunctionClauseError, fn -> CastleCapabilityIntake.fetch(nil) end

    assert_raise FunctionClauseError, fn ->
      CastleCapabilityIntake.fetch(:"seanchatmangpt/ash_expo")
    end
  end

  test "positive control: mmdio returns the success shape" do
    assert {:ok, donor} = CastleCapabilityIntake.fetch("seanchatmangpt/mmdio")
    assert donor.repository == "seanchatmangpt/mmdio"
    assert donor.placement == :powerless_document_projection
  end

  test "ash_expo donor is registered and fetchable (static registry, no network)" do
    assert {:ok, donor} = CastleCapabilityIntake.fetch("seanchatmangpt/ash_expo")
    assert donor.sha == "024852b92330c76e12d0ab26531ef1e511c71041"
    assert donor.capability == :mobile_surface
    assert donor.disposition == :wrap
    assert donor.placement == :mobile_surface
    refute CastleCapabilityIntake.canonical_truth?(donor)
    refute CastleCapabilityIntake.actuation_authority?(donor)
  end
end
