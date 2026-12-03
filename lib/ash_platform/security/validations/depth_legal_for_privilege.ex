defmodule AshPlatform.Security.Validations.DepthLegalForPrivilege do
  @moduledoc """
  Rejects a role grant whose depth the privilege's resource cannot support.

  An `:organization_owned` resource has no owner and no business unit, so a
  `:basic` or `:local` grant on it reaches exactly zero records. That is worse
  than an error, because in an admin UI it *looks* like a deliberate restriction:
  someone will read "Read Currency — User" as "can read their own currencies" and
  file a bug when the list comes back empty.

  It reads the privilege the grant names through the resource's `privilege`
  relationship, and its `can_be_basic`/`can_be_local`/`can_be_deep`/`can_be_global`
  flags, which the privilege catalogue writes from each resource's ownership model.
  """

  use Ash.Resource.Validation

  require Ash.Query

  @impl true
  def validate(changeset, _opts, _context) do
    depth = Ash.Changeset.get_attribute(changeset, :depth)
    privilege_id = Ash.Changeset.get_attribute(changeset, :privilege_id)

    with {:ok, privilege} <- fetch_privilege(changeset.resource, privilege_id),
         :ok <- check(privilege, depth) do
      :ok
    else
      {:error, %Ash.Error.Changes.InvalidAttribute{} = error} -> {:error, error}
      {:error, reason} when is_binary(reason) -> invalid(reason)
      # A missing privilege is the foreign key's problem to report, not ours --
      # duplicating it here would produce two errors for one mistake.
      :missing -> :ok
    end
  end

  defp fetch_privilege(_resource, nil), do: :missing

  defp fetch_privilege(resource, privilege_id) do
    Ash.Resource.Info.relationship(resource, :privilege).destination
    |> Ash.Query.filter(id == ^privilege_id)
    |> Ash.Query.select([:id, :name, :can_be_basic, :can_be_local, :can_be_deep, :can_be_global])
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, nil} -> :missing
      {:ok, privilege} -> {:ok, privilege}
      {:error, error} -> {:error, error}
    end
  end

  defp check(privilege, depth) do
    allowed? =
      case depth do
        :basic -> privilege.can_be_basic
        :local -> privilege.can_be_local
        :deep -> privilege.can_be_deep
        :global -> privilege.can_be_global
        _ -> false
      end

    if allowed? do
      :ok
    else
      {:error,
       """
       #{privilege.name} cannot be granted at the #{depth} depth, because its \
       resource's ownership model does not support it. A grant at this depth \
       would reach no records at all while appearing in the UI as a restriction. \
       Legal depths for this privilege: #{legal(privilege)}.\
       """}
    end
  end

  defp legal(privilege) do
    [
      {:basic, privilege.can_be_basic},
      {:local, privilege.can_be_local},
      {:deep, privilege.can_be_deep},
      {:global, privilege.can_be_global}
    ]
    |> Enum.filter(&elem(&1, 1))
    |> Enum.map_join(", ", &to_string(elem(&1, 0)))
  end

  defp invalid(message) do
    {:error,
     Ash.Error.Changes.InvalidAttribute.exception(
       field: :depth,
       message: message
     )}
  end
end
