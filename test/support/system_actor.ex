defmodule AshPlatform.Test.SystemActor do
  @moduledoc false
  use AshPlatform.SystemActor,
    actors: [
      oban: "The job runner.",
      seed: "Seeding.",
      ai: "An attribution label with no authority.",
      system: "Generic fallback."
    ],
    machinery: :oban,
    unprivileged: [:ai]
end
