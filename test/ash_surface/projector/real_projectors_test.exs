defmodule AshSurface.Projector.RealProjectorsTest do
  @moduledoc """
  Chicago-style test: one manifest-derived IR runs through the real
  `AshSurface.Projector.Expo` and `AshSurface.Projector.VoiceKiosk`. No doubles;
  assertions are on returned artifacts, written files, and typed errors.
  """

  use ExUnit.Case, async: false

  alias Ash.Info.Manifest
  alias AshSurface.Fixtures.VolunteerMilestone
  alias AshSurface.Projector.Expo
  alias AshSurface.Projector.IR
  alias AshSurface.Projector.VoiceKiosk

  @expo_keys ~w(schemas actions events receipts mjs tanstack)

  setup do
    assert {:ok, manifest} =
             Manifest.generate(
               otp_app: :ash_surface,
               action_entrypoints: [
                 {VolunteerMilestone, :record},
                 {VolunteerMilestone, :read}
               ]
             )

    assert {:ok, surface} = AshSurface.from_manifest(manifest, profile: %{audience: :zoe_kingdom})
    assert {:ok, ir} = IR.from_surface(surface)

    dir =
      Path.join(
        System.tmp_dir!(),
        "real_projectors_#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(dir) end)

    %{surface: surface, ir: ir, dir: dir}
  end

  defp expo_names(prefix) do
    [
      "#{prefix}.schemas.mjs",
      "#{prefix}.actions.mjs",
      "#{prefix}.events.mjs",
      "#{prefix}.receipts.mjs",
      "#{prefix}.mjs",
      "#{prefix}.tanstack.mjs"
    ]
  end

  test "both projectors accept the identical IR and agree on action count", %{
    surface: surface,
    ir: ir
  } do
    assert {:ok, _expo, expo_meta} = IR.project(Expo, ir, [])
    assert {:ok, _voice, voice_meta} = IR.project(VoiceKiosk, ir, [])

    assert length(surface.action_ids) == 2
    assert expo_meta.action_count == length(surface.action_ids)
    assert voice_meta.intent_count == length(surface.action_ids)
    assert expo_meta.action_count == voice_meta.intent_count
  end

  test "Expo emits its six artifact keys under the default prefix", %{ir: ir} do
    assert {:ok, artifacts, meta} = Expo.project_ir(ir, [])

    assert meta.prefix == "zoela_surface"
    assert artifacts |> Map.keys() |> Enum.sort() == Enum.sort(expo_names("zoela_surface"))
    assert length(@expo_keys) == map_size(artifacts)
    assert Enum.all?(Map.values(artifacts), &(is_binary(&1) and &1 != ""))
  end

  test "VoiceKiosk JSON carries kind, surfaceDigest and intents for every surface action", %{
    surface: surface,
    ir: ir
  } do
    assert {:ok, %{"voice_kiosk.voice.json" => json}, meta} = VoiceKiosk.project_ir(ir, [])
    assert meta.prefix == "voice_kiosk"

    assert %{"kind" => "voice_kiosk", "surfaceDigest" => digest, "intents" => intents} =
             Jason.decode!(json)

    assert digest == surface.digest
    assert intents |> Enum.map(& &1["actionId"]) |> Enum.sort() == Enum.sort(surface.action_ids)
  end

  test "fixture actions carry no delegated authority, so every intent is an ANSWER", %{
    surface: surface,
    ir: ir
  } do
    # Verified by reading ash_surface.ex: doAuthority/authorityBoundary are
    # delegated facts read from custom.ash_surface, nil for the fixture.
    actions = get_in(surface.contract, ["surface", "actions"])
    assert length(actions) == 2
    assert Enum.all?(actions, &(&1["doAuthority"] == nil and &1["authorityBoundary"] == nil))

    assert {:ok, %{"voice_kiosk.voice.json" => json}, _} = VoiceKiosk.project_ir(ir, [])
    %{"intents" => intents} = Jason.decode!(json)

    assert length(intents) == 2
    assert Enum.all?(intents, &(&1["mode"] == "ANSWER"))
    assert Enum.all?(intents, &(&1["autoExecute"] == false))

    read = Enum.find(intents, &String.ends_with?(&1["actionId"], "read"))
    assert read["mode"] == "ANSWER"
    assert read["prompt"] == String.replace(read["prompt"], "Please confirm: ", "")
  end

  test "prefix and target_dir are honored and written files equal returned content", %{
    ir: ir,
    dir: dir
  } do
    opts = [prefix: "kiosk_x", target_dir: dir]

    assert {:ok, expo, _} = Expo.project_ir(ir, opts)
    assert {:ok, voice, _} = VoiceKiosk.project_ir(ir, opts)

    assert expo |> Map.keys() |> Enum.sort() == Enum.sort(expo_names("kiosk_x"))
    assert Map.keys(voice) == ["kiosk_x.voice.json"]

    for {file, content} <- Map.merge(expo, voice) do
      assert File.read!(Path.join(dir, file)) == content
    end

    assert dir |> File.ls!() |> Enum.sort() ==
             Enum.sort(expo_names("kiosk_x") ++ ["kiosk_x.voice.json"])
  end

  test "projection is deterministic across two runs", %{ir: ir} do
    assert Expo.project_ir(ir, []) == Expo.project_ir(ir, [])
    assert VoiceKiosk.project_ir(ir, []) == VoiceKiosk.project_ir(ir, [])
  end

  test "a tampered contract is refused by both projectors with the same error", %{ir: ir} do
    tampered = put_in(ir, [:ash, :contract], Map.put(ir.ash.contract, "tampered", true))

    assert {:error, {:surface_digest_mismatch, claimed, actual}} = Expo.project_ir(tampered, [])
    assert claimed == ir.ash.digest
    assert actual != claimed

    assert VoiceKiosk.project_ir(tampered, []) == Expo.project_ir(tampered, [])
  end

  test "a tampered digest is refused by both projectors with the same error", %{ir: ir} do
    tampered = put_in(ir, [:ash, :digest], String.duplicate("0", String.length(ir.ash.digest)))

    assert {:error, {:surface_digest_mismatch, _, actual}} = Expo.project_ir(tampered, [])
    assert actual == ir.ash.digest
    assert VoiceKiosk.project_ir(tampered, []) == Expo.project_ir(tampered, [])
  end
end
