defmodule AshPlatform.Security.Changes.StampPrivilegeGrant do
  @moduledoc """
  Puts into a privilege grant's audit metadata whether the grant made a role that people
  hold privileged (`privileged`), and when it did, the role's name for the reviewer
  (`role_name`), so a review can treat it as it treats a privileged role assigned.

  A role assigned to people today can become privileged tomorrow by one more role
  privilege row: nobody is assigned anything, yet every holder can now administer
  authority. The grant is stamped `privileged` when all three hold:

    * the privilege granted is privileged (`AshPlatform.Security.PrivilegeCatalogue`);
    * the role held no privileged privilege before, so a role that already was one (an
      administrator role gaining a new resource's privileges at deploy, a repeat of a
      grant) adds no alarm of its own;
    * someone holds the role now, directly or through a team
      (`AshPlatform.Security.PrivilegedRoles`). A role nobody holds raises the alarm when
      it is assigned, or when someone joins a team that holds it.

  On the host's role privilege resource, naming its `AshPlatform.Security.PrivilegedRoles`
  module:

      change {AshPlatform.Security.Changes.StampPrivilegeGrant,
              privileged_roles: MyApp.Security.PrivilegedRoles}

  The reads run in a `before_action`, after the action's policies admitted the caller,
  without authorization in the call's tenant: this is the action's own write path, not a
  policy check. They override anything a caller put in the context under
  `:ash_events_metadata`.
  """

  use Ash.Resource.Change

  @impl true
  def init(opts) do
    case Keyword.fetch(opts, :privileged_roles) do
      {:ok, module} when is_atom(module) and not is_nil(module) -> {:ok, opts}
      _ -> {:error, "StampPrivilegeGrant needs `privileged_roles:`, the host's module"}
    end
  end

  @impl true
  def change(changeset, opts, _context) do
    roles = Keyword.fetch!(opts, :privileged_roles)

    Ash.Changeset.before_action(changeset, fn changeset ->
      role_id = Ash.Changeset.get_attribute(changeset, :role_id)
      privilege_id = Ash.Changeset.get_attribute(changeset, :privilege_id)
      read_opts = [authorize?: false, tenant: changeset.tenant]

      stamped =
        if makes_privileged?(roles, role_id, privilege_id, read_opts),
          do: %{"privileged" => true, "role_name" => roles.role_name(role_id, read_opts)},
          else: %{"privileged" => false}

      stamp(changeset, stamped)
    end)
  end

  # Cheapest first: most grants are of a privilege that is not privileged, and a role being
  # built (a tenant's seeding) is held by nobody yet.
  defp makes_privileged?(roles, role_id, privilege_id, opts) do
    roles.privileged_privilege?(privilege_id) and
      roles.holder_ids(role_id, opts) != [] and
      not roles.privileged?(role_id, opts)
  end

  defp stamp(changeset, stamped) do
    metadata =
      changeset.context
      |> Map.get(:ash_events_metadata, %{})
      |> then(&if(is_map(&1), do: &1, else: %{}))
      |> Map.drop(["role_name", "privileged"])
      |> Map.merge(Map.reject(stamped, fn {_key, value} -> is_nil(value) end))

    Ash.Changeset.set_context(changeset, %{ash_events_metadata: metadata})
  end
end
