defmodule AshPlatform.Library.Act do
  @moduledoc false
  # What the Library's changes share: who is acting, in which tenant, and refusing.

  alias Ash.Error.Changes.InvalidChanges
  alias Ash.Resource.Info
  alias AshPlatform.{Attribution, SystemActor}
  alias AshPlatform.Security.ActorContext

  @type who :: %{id: Ash.UUID.t(), operator: Ash.UUID.t() | nil}

  # Runs `fun` before the action, inside its transaction and after authorization, once the
  # tenant and the actor are known. `automation?: true` lets an automation principal act for
  # the person it names. `fun` answers a changeset or `{:error, message}`.
  def before(changeset, context, opts \\ [], fun) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      with :ok <- tenant(changeset),
           {:ok, who} <- who(context.actor, opts),
           %Ash.Changeset{} = changeset <- fun.(changeset, who) do
        changeset
      else
        {:error, message} -> refuse(changeset, message)
      end
    end)
  end

  def refuse(changeset, message),
    do: Ash.Changeset.add_error(changeset, InvalidChanges.exception(message: message))

  def read_opts(changeset, context), do: [actor: context.actor, tenant: changeset.tenant]

  # Records who acted, in `<prefix>_by_id` and `<prefix>_on_behalf_by_id`.
  def stamp(changeset, :nominated, who),
    do: put(changeset, nominated_by_id: who.id, nominated_on_behalf_by_id: who.operator)

  def stamp(changeset, :reviewed, who),
    do:
      put(changeset,
        reviewed_by_id: who.id,
        reviewed_on_behalf_by_id: who.operator,
        reviewed_at: DateTime.utc_now()
      )

  def stamp(changeset, :offered, who),
    do:
      put(changeset,
        offered_by_id: who.id,
        offered_on_behalf_by_id: who.operator,
        offered_at: DateTime.utc_now()
      )

  def stamp(changeset, :withdrawn, who),
    do:
      put(changeset,
        withdrawn_by_id: who.id,
        withdrawn_on_behalf_by_id: who.operator,
        withdrawn_at: DateTime.utc_now()
      )

  def put(changeset, attributes),
    do: Ash.Changeset.force_change_attributes(changeset, Map.new(attributes))

  # A tenant-scoped resource on the platform base accepts a call that names no tenant, and
  # would then write a row that belongs to none.
  defp tenant(changeset) do
    if Info.multitenancy_strategy(changeset.resource) && is_nil(changeset.tenant),
      do: {:error, "the Library needs a tenant"},
      else: :ok
  end

  defp who(%SystemActor{}, _opts), do: {:error, "only a person may do this"}

  defp who(%{id: id} = actor, opts) when is_binary(id) do
    if ActorContext.automation?(actor) and not Keyword.get(opts, :automation?, false),
      do: {:error, "only a person may do this"},
      else: {:ok, %{id: id, operator: Attribution.operator_id(actor)}}
  end

  defp who(_actor, _opts), do: {:error, "only a person may do this"}
end
