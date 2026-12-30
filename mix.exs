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
      Give every Ash resource in your app ownership, tenancy, audit, soft delete and
      authorization from one base. Access is the sum of role grants, and policy checks never query.
      """,
      source_url: @source_url,
      deps: deps(),
      package: package(),
      docs: [
        main: "readme",
        extras: [
          "README.md",
          "documentation/privileges.md",
          "documentation/development.md",
          "CHANGELOG.md"
        ]
      ]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      # Test-only: the static checks behind test/serial_files_guard_test.exs.
      {:scoped_env, github: "lukegalea/scoped_env", tag: "v0.2.0", only: :test, runtime: false},
      # 3.36.1: signals, which the Library emits.
      {:ash, "~> 3.36 and >= 3.36.1"},
      # Only the `laws` env compiles Lynx, and compiling it builds Lean. A default
      # `mix test` therefore needs no Lean toolchain: `MIX_ENV=laws mix test --only laws`
      # is the proof run, and CI's `laws` job is where it happens.
      #
      # Pinned to the branch that fixes the worker-exit deadlock (josevalim/lynx#91,
      # measured on ash_strangler's hosted laws job: a worker's stdin-watchdog task held
      # glibc's stdin FILE lock in a blocking `getLine` while the worker's exit-time
      # `_IO_flush_all` waited on it, so every verification hung). This ref brings the
      # worker-mode runner, which verifies each file in a worker process of its own.
      # When the upstream PR merges, move this pin to the upstream commit and this
      # comment back to a plain pin note.
      {:lynx,
       github: "lukegalea/lynx", ref: "f11333dc13ffae205d997066a0b67ff7e12f6624", only: :laws},
      {:spark, "~> 2.0"},
      # A host brings its own. The Library fragments compile only where it is present, so it
      # is optional rather than required.
      {:ash_state_machine, "~> 0.2", optional: true},
      # The Library's test host: its races, rollbacks and unique offer need a real database.
      {:ash_postgres, "~> 2.15", only: :test},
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
      files:
        ~w(lib .formatter.exs mix.exs README.md LICENSE usage-rules.md CHANGELOG.md documentation)
    ]
  end
end
