defmodule AshPlatform.Attribution do
  @moduledoc """
  An actor acting on someone else's behalf: the subject whose authority applies, and the
  operator who is at the keyboard.

      actor = AshPlatform.Attribution.acting_as(subject, operator)
      Ash.update!(changeset, actor: actor)

  The subject's own grants decide what the call may do; the operator rides along as
  metadata on the actor (`:impersonator_id`). `AshPlatform.Changes.StampProvenance` writes
  the operator into a record's `created_on_behalf_by_id` / `modified_on_behalf_by_id`, and
  a host's audit metadata can carry it into every event, so "the subject's record, changed
  by a support engineer" stays answerable.

  This is attribution only. Whether an operator is *allowed* to act as someone is the
  host's decision, made before it builds such an actor.
  """

  @metadata_key :impersonator_id

  @doc """
  Returns `subject` as an actor whose actions are attributed to `operator` as well.

  `operator` may be a struct with an `id` or an id.
  """
  @spec acting_as(struct(), struct() | Ash.UUID.t() | nil) :: struct()
  def acting_as(subject, nil), do: subject
  def acting_as(subject, %{id: operator_id}), do: acting_as(subject, operator_id)

  def acting_as(subject, operator_id) when is_binary(operator_id),
    do: Ash.Resource.put_metadata(subject, @metadata_key, operator_id)

  @doc "The operator behind an actor, or `nil` when the actor is acting as themselves."
  @spec operator_id(term()) :: Ash.UUID.t() | nil
  def operator_id(%{__metadata__: metadata}) when is_map(metadata),
    do: Map.get(metadata, @metadata_key)

  def operator_id(_actor), do: nil

  @doc "Whether this actor is acting on someone else's behalf."
  @spec on_behalf?(term()) :: boolean()
  def on_behalf?(actor), do: not is_nil(operator_id(actor))
end
