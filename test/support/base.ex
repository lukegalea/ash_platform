defmodule AshPlatform.Test.Resource do
  @moduledoc false
  # The test host's base: no event log, so every test resource passes `audit?: false`.
  use AshPlatform.Resource, engines: [AshPlatform.Test.EngineCheck]
end

defmodule AshPlatform.Test.EngineCheck do
  @moduledoc false
  # Stands in for an engine package's interaction check: a call is the engine's when its
  # private context says so.
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts), do: "the test engine marked this call"

  @impl true
  def match?(_actor, %{subject: %{context: %{private: %{test_engine?: true}}}}, _opts),
    do: true

  def match?(_actor, _context, _opts), do: false
end
