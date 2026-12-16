defmodule AshPlatform.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/lukegalea/ash_platform"

  def project do
    [
      app: :ash_platform,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      description: """
      The platform base resource and its grant model for Ash: ownership, provenance,
      lifecycle, tenancy, audit and soft delete inherited by every resource, and an
      additive union of grants whose checks never query. The package ships the base
      builder, the checks and the actor context machinery; the host declares its base,
      its context and its concrete resources.
      """,
      source_url: @source_url,
      deps: deps(),
      package: package(),
      docs: [main: "readme", extras: ["README.md", "CHANGELOG.md"]]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:ash, "~> 3.34"},
      # Only the `laws` env compiles Lynx, and compiling it builds Lean. A default
      # `mix test` therefore needs no Lean toolchain: `MIX_ENV=laws mix test --only laws`
      # is the proof run, and CI's `laws` job is where it happens.
      #
      # Pinned deliberately behind the worker-mode runner: refs from josevalim/lynx#12094's
      # era onward spawn `--worker` processes whose stdin-watchdog task deadlocks the
      # worker's exit against glibc's stdin FILE lock (watcher holds it in a blocking
      # `getLine`, `_IO_flush_all` waits on it at exit) — every verification then hangs on
      # hosted runners. Measured and fixed upstream in josevalim/lynx#91; this pin
      # (88f26c2) predates worker mode and verifies in-process, so it is unaffected.
      # Bump past worker mode only with #91 (or its equivalent) in the new ref.
      {:lynx,
       github: "josevalim/lynx", ref: "88f26c2cc842858e4eb74a0546c8af69e8e0e13d", only: :laws},
      {:spark, "~> 2.0"},
      # Test resources drive the lifecycle with it; a host brings its own.
      {:ash_state_machine, "~> 0.2", only: [:dev, :test]},
      {:picosat_elixir, "~> 0.2", only: [:dev, :test]},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      # Required by Spark.Formatter, which formats the DSL blocks.
      {:sourceror, "~> 1.7", only: [:dev, :test]}
    ]
  end

  defp package do
    [
      maintainers: ["Luke Galea"],
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib .formatter.exs mix.exs README.md LICENSE usage-rules.md CHANGELOG.md)
    ]
  end
end
