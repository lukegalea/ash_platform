defmodule AshPlatform.Library.Offer.Changes.Offer do
  @moduledoc "Offers the version of an accepted nomination, if it is still what was reviewed."

  use Ash.Resource.Change

  alias AshPlatform.Library.{Act, Nomination}

  @impl true
  def change(changeset, _opts, context) do
    Act.before(changeset, context, fn changeset, who ->
      opts = Act.read_opts(changeset, context)

      with {:ok, nomination} <- accepted(changeset, opts),
           :ok <- Nomination.Info.unchanged(nomination, opts) do
        changeset
        |> Act.stamp(:offered, who)
        |> Act.put(Map.take(nomination, [:kind, :key, :version, :content_hash, :dependencies]))
      end
    end)
  end

  # Read as the caller, so a nomination they may not read, another tenant's and one that does
  # not exist get the same answer.
  defp accepted(changeset, opts) do
    resource = Spark.Dsl.Extension.get_opt(changeset.resource, [:library_offer], :nomination)
    id = Ash.Changeset.get_attribute(changeset, :nomination_id)

    case Ash.get(resource, id, opts) do
      {:ok, %{state: :accepted} = nomination} -> {:ok, nomination}
      {:ok, _nomination} -> {:error, "the nomination has not been accepted"}
      {:error, _error} -> {:error, "the nomination was not found"}
    end
  end
end

defmodule AshPlatform.Library.Offer.Changes.Withdraw do
  @moduledoc "Ends an offer that has not been withdrawn yet."

  use Ash.Resource.Change

  import Ash.Expr

  # Optional: without it the fragments that use these changes are not compiled either.
  @compile {:no_warn_undefined, AshStateMachine}

  alias AshPlatform.Library.Act

  @impl true
  def change(changeset, _opts, context) do
    changeset
    |> Ash.Changeset.filter(expr(state == :offered))
    |> AshStateMachine.transition_state(:withdrawn)
    |> Act.before(context, &Act.stamp(&1, :withdrawn, &2))
  end
end
