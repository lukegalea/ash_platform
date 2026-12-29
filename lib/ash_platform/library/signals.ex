defmodule AshPlatform.Library.Signals do
  @moduledoc """
  What the Library tells the rest of the application.

  Each signal is emitted after its action and inside its transaction. It carries ids and the
  exact reference, never a person, a note or a reason. A listener that needs more reads the row.

  An inline listener that fails undoes the act. Queue anything slow or external, read the
  current state before acting on it, and keep a regular catch-up pass: signals are not replayed.
  """

  use Ash.Signals

  signals do
    signal :nominated do
      argument :nomination_id, :uuid, allow_nil?: false
      argument :kind, :string, allow_nil?: false
      argument :key, :string, allow_nil?: false
      argument :version, :string, allow_nil?: false
      argument :content_hash, :string, allow_nil?: false
    end

    signal :reviewed do
      argument :nomination_id, :uuid, allow_nil?: false
      argument :outcome, :atom, allow_nil?: false, constraints: [one_of: [:accepted, :declined]]
      argument :kind, :string, allow_nil?: false
      argument :key, :string, allow_nil?: false
      argument :version, :string, allow_nil?: false
      argument :content_hash, :string, allow_nil?: false
    end

    signal :offered do
      argument :offer_id, :uuid, allow_nil?: false
      argument :nomination_id, :uuid, allow_nil?: false
      argument :kind, :string, allow_nil?: false
      argument :key, :string, allow_nil?: false
      argument :version, :string, allow_nil?: false
      argument :content_hash, :string, allow_nil?: false
    end

    signal :withdrawn do
      argument :offer_id, :uuid, allow_nil?: false
      argument :nomination_id, :uuid, allow_nil?: false
      argument :kind, :string, allow_nil?: false
      argument :key, :string, allow_nil?: false
      argument :version, :string, allow_nil?: false
      argument :content_hash, :string, allow_nil?: false
    end
  end
end
