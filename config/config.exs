import Config

config :ash, default_string_length_count: :codepoints

if config_env() == :test do
  config :ash, disable_async?: true
  config :ash_platform, actor_context: AshPlatform.Test.ActorContext
end

if config_env() == :test do
  config :logger, level: :warning
end
