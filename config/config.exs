import Config

config :ash, default_string_length_count: :codepoints

if config_env() == :test do
  config :ash, disable_async?: true
  config :ash_platform, actor_context: AshPlatform.Test.ActorContext

  # The test hosts on Postgres. `MIX_ENV=test mix ash.codegen <name>` writes its migrations.
  config :ash_platform,
    ecto_repos: [AshPlatform.Test.Repo],
    ash_domains: [AshPlatform.Test.Library, AshPlatform.Test.LiveRows.Domain],
    live_rows_hierarchy: [mode: :manager]

  config :ash_platform, AshPlatform.Test.Repo,
    hostname: System.get_env("DB_HOST", "localhost"),
    port: String.to_integer(System.get_env("PGPORT", "5432")),
    username: System.get_env("DB_USER", "postgres"),
    password: System.get_env("DB_PASSWORD", "postgres"),
    database: "ash_platform_test#{System.get_env("MIX_TEST_PARTITION")}",
    pool: Ecto.Adapters.SQL.Sandbox
end

if config_env() == :test do
  config :logger, level: :warning
end
