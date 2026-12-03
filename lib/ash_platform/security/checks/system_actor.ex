defmodule AshPlatform.Security.Checks.SystemActor do
  @moduledoc """
  True when the actor is a non-human system actor, except one its catalogue declares
  `unprivileged` (an attribution label with no authority), which never matches.

  Used as a `bypass` rather than as another `authorize_if` in the union, because
  it is categorically different from the grant paths: it is not "this actor has
  been granted this", it is "this actor is not subject to grants".

  A simple check rather than a filter check — the answer does not depend on the
  record, so there is no filter to build and reads are not narrowed.

  See `AshPlatform.SystemActor` for why system actors are compile-time
  constants rather than rows with a superuser role, and
  `AshPlatform.Security.Policies` for where this sits in the policy set.
  """

  use Ash.Policy.SimpleCheck

  alias AshPlatform.Security.ActorContext
  alias AshPlatform.SystemActor

  @impl true
  def describe(_opts), do: "actor is a system actor (never an unprivileged one)"

  @impl true
  # An unprivileged system actor is an attribution label, not an authority. It never
  # bypasses grants: work it labels runs as the requesting person, or as an automation
  # principal holding grant rows.
  def match?(%SystemActor{} = actor, _authorizer, _opts), do: SystemActor.privileged?(actor)

  def match?(actor, _authorizer, _opts) do
    cond do
      ActorContext.context?(actor) -> actor.system?
      context = ActorContext.attached(actor) -> context.system?
      true -> false
    end
  end
end
