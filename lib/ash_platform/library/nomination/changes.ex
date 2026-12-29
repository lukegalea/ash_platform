defmodule AshPlatform.Library.Nomination.Changes.Nominate do
  @moduledoc "Checks the version named, and records who nominated it and everything it uses."

  use Ash.Resource.Change

  alias AshPlatform.Library.{Act, Nomination, Ref, Resolver}

  @impl true
  def change(changeset, _opts, context) do
    Act.before(changeset, context, [automation?: true], fn changeset, who ->
      resolver = Nomination.Info.resolver(changeset.resource)

      with {:ok, ref} <- named(changeset),
           {:ok, pins} <- Resolver.pin(resolver, ref, Act.read_opts(changeset, context)) do
        changeset
        |> Act.stamp(:nominated, who)
        |> Act.put(dependencies: Enum.map(pins, &Ref.to_map/1))
      end
    end)
  end

  defp named(changeset) do
    with {:error, _missing} <- Ref.new(changeset.attributes),
         do: {:error, "a nomination names a kind, key, version and content hash"}
  end
end

defmodule AshPlatform.Library.Nomination.Changes.Review do
  @moduledoc """
  Records a second person's answer.

  The update is fenced on the nomination still waiting, so of two people reviewing at once one
  succeeds and the other gets a stale record.
  """

  use Ash.Resource.Change

  import Ash.Expr

  # Optional: without it the fragments that use these changes are not compiled either.
  @compile {:no_warn_undefined, AshStateMachine}

  alias AshPlatform.Library.{Act, Nomination}

  @impl true
  def change(changeset, _opts, context) do
    changeset
    |> Ash.Changeset.filter(expr(state == :nominated))
    |> AshStateMachine.transition_state(Ash.Changeset.get_argument(changeset, :outcome))
    |> Act.before(context, fn changeset, reviewer ->
      # Read again: the caller's copy may leave out who nominated.
      nomination = stored(changeset)

      with :ok <- second_person(nomination, reviewer),
           :ok <- Nomination.Info.unchanged(nomination, Act.read_opts(changeset, context)) do
        Act.stamp(changeset, :reviewed, reviewer)
      end
    end)
  end

  defp stored(changeset) do
    Ash.get!(changeset.resource, Map.take(changeset.data, [:id]),
      tenant: changeset.tenant,
      authorize?: false
    )
  end

  defp second_person(nomination, reviewer) do
    nominators = [nomination.nominated_by_id, nomination.nominated_on_behalf_by_id]

    if Enum.any?([reviewer.id, reviewer.operator], &(&1 && &1 in nominators)),
      do: {:error, "a nomination is reviewed by someone who did not make it"},
      else: :ok
  end
end
