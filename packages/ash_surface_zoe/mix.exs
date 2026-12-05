defmodule AshSurfaceZoe.MixProject do
  use Mix.Project

  # Versioned independently of ash_surface core (see README "Versioning").
  @version "0.1.0"
  @source_url "https://github.com/seanchatmangpt/ash_surface"

  def project do
    [
      app: :ash_surface_zoe,
      version: @version,
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: "ZOE / DfCM devotional human-surface family for ash_surface",
      source_url: @source_url,
      package: package()
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  def application do
    [extra_applications: [:logger]]
  end

  # The core dependency is a path dependency while the package lives in the
  # ash_surface monorepo. Its transitive deps (ash, spark, ash_a2a, ...) come
  # from core's own mix.exs and mix.lock is regenerated here; ash/spark/jason
  # are restated at core's constraints so this package compiles on its own.
  defp deps do
    [
      {:ash_surface, path: "../.."},
      {:ash, "~> 3.0 and >= 3.38.0"},
      {:spark, "~> 2.7"},
      {:jason, "~> 1.4"},
      {:stream_data, "~> 1.4", runtime: false},
      # SWAP_TO_HEX_ON_RELEASE: path dep until ash_r2rml 26.11.25 is on Hex
      # override: true so the sibling path wins over the Hex ash_r2rml that ash_a2a (optional) requires
      {:ash_r2rml, path: "../../../ash_r2rml", runtime: false, override: true},
      # SWAP_TO_HEX_ON_RELEASE: pinned to the mix.lock commit until the needed ash_a2a is on Hex
      {:ash_a2a,
       git: "https://github.com/seanchatmangpt/ash_a2a.git",
       ref: "d1147187da32728bb1a9068be7c7f24d33cb95c8",
       runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib priv .formatter.exs mix.exs README.md CHANGELOG.md),
      maintainers: ["Sean Chatman"]
    ]
  end
end
