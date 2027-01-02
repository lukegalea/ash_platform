defmodule AshPlatform.LibraryCase do
  @moduledoc """
  Tests that use a test host on Postgres: the Library's, or `AshPlatform.Test.LiveRows`. Only these need a database: the repo
  starts, and its database is created and migrated, when the first of them runs.
  """

  use ExUnit.CaseTemplate

  alias AshPlatform.Test.Repo
  alias Ecto.Adapters.SQL.Sandbox

  setup_all do
    Repo.__adapter__().storage_up(Repo.config())
    start_supervised!(Repo)
    Ecto.Migrator.run(Repo, Path.expand("priv/repo/migrations"), :up, all: true, log: false)
    Sandbox.mode(Repo, :manual)
    :ok
  end

  # `@tag :committed`: real connections, so two transactions can race. The test's rows are
  # deleted when it ends.
  setup tags do
    if tags[:committed] do
      Sandbox.mode(Repo, :auto)

      on_exit(fn ->
        for table <- ~w(library_entries library_offers library_nominations),
            do: Repo.query!("DELETE FROM #{table}")

        Sandbox.mode(Repo, :manual)
      end)
    else
      owner = Sandbox.start_owner!(Repo, shared: true)
      on_exit(fn -> Sandbox.stop_owner(owner) end)
    end

    :ok
  end
end
