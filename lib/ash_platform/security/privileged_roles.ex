defmodule AshPlatform.Security.PrivilegedRoles do
  @moduledoc """
  Which roles are privileged, by what they grant, and who holds a role: the reads behind
  stamps that put into a grant's audit metadata whether it reached someone with authority
  (`AshPlatform.Security.Changes.StampPrivilegeGrant`), so a review can alarm on it.

  A role is privileged when it holds a privileged privilege
  (`AshPlatform.Security.PrivilegeCatalogue`), whatever its name: a renamed role is as
  privileged as it was, and a role called "Administrator" that grants nothing is not.

  ## The host declares its module

  The reads run over the host's own resources, so the host declares the module:

      defmodule MyApp.Security.PrivilegedRoles do
        use AshPlatform.Security.PrivilegedRoles,
          actor_context: MyApp.Security.ActorContext,
          privilege: MyApp.Security.Privilege,
          role: MyApp.Security.Role
      end

  `:actor_context` is the host's `AshPlatform.Security.ActorContext` module: the role
  rows, role privileges and team memberships are read from the resources it names, so
  who is assigned a role here is who the context asks about. `:privilege` is the host's privilege
  resource, which implements `AshPlatform.Security.PrivilegeCatalogue`. `:role` is the
  host's role resource; `role_name/2` reads its `name`.

  The `use` defines `privileged_role_ids/2`, `privileged?/2`, `privileged_privilege?/1`,
  `holder_ids/2` and `role_name/2`.

  ## Never from a policy

  These read. They run on an action's own write path, in a `before_action` after the
  action's policies admitted the caller, or in a resolver, never in a policy check.
  `opts` carries the reads' tenant and authorization.
  """

  require Ash.Query

  alias AshPlatform.Security.ActorContext

  @doc false
  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      @ash_platform_privileged_roles Map.new(
                                       Keyword.take(opts, [:actor_context, :privilege, :role])
                                     )

      for key <- [:actor_context, :privilege, :role],
          not Map.has_key?(@ash_platform_privileged_roles, key) do
        raise ArgumentError,
              "use AshPlatform.Security.PrivilegedRoles needs the #{inspect(key)} option"
      end

      @doc false
      def __sources__, do: @ash_platform_privileged_roles

      @doc """
      The ids among `role_ids` whose roles hold a privileged privilege, in the tenant in
      `opts`. A revoked grant does not count.
      """
      @spec privileged_role_ids([Ash.UUID.t() | nil], keyword()) :: MapSet.t(Ash.UUID.t())
      def privileged_role_ids(role_ids, opts),
        do: AshPlatform.Security.PrivilegedRoles.privileged_role_ids(__MODULE__, role_ids, opts)

      @doc "Whether the role `role_id` holds a privileged privilege."
      @spec privileged?(Ash.UUID.t() | nil, keyword()) :: boolean()
      def privileged?(role_id, opts),
        do: MapSet.member?(privileged_role_ids([role_id], opts), role_id)

      @doc "Whether the privilege `privilege_id` is privileged. An unknown id is not."
      @spec privileged_privilege?(Ash.UUID.t() | nil) :: boolean()
      def privileged_privilege?(privilege_id),
        do: AshPlatform.Security.PrivilegedRoles.privileged_privilege?(__MODULE__, privilege_id)

      @doc """
      The people who hold the role `role_id` now, in the tenant in `opts`: assigned it
      directly, or members of a team that holds it, while the assignment is in force
      (`valid_until` unset or later than now) and the team is not archived.

      A deleted role still has the holders it was assigned to, because restoring it gives
      it back to them: a review of a change to the role is about these people. What they
      may do now is the actor context's to answer, which counts live roles only.
      """
      @spec holder_ids(Ash.UUID.t() | nil, keyword()) :: [Ash.UUID.t()]
      def holder_ids(role_id, opts),
        do: AshPlatform.Security.PrivilegedRoles.holder_ids(__MODULE__, role_id, opts)

      @doc "The name of the role `role_id`, or nil."
      @spec role_name(Ash.UUID.t() | nil, keyword()) :: String.t() | nil
      def role_name(role_id, opts),
        do: AshPlatform.Security.PrivilegedRoles.role_name(__MODULE__, role_id, opts)
    end
  end

  @doc false
  def privileged_role_ids(mod, role_ids, opts) do
    case role_ids |> Enum.reject(&is_nil/1) |> Enum.uniq() do
      [] ->
        MapSet.new()

      role_ids ->
        privilege_ids = privileged_privilege_ids(mod)

        mod
        |> source(:role_privilege)
        |> Ash.Query.filter(role_id in ^role_ids and privilege_id in ^privilege_ids)
        |> Ash.Query.select([:role_id])
        |> Ash.read!(opts)
        |> MapSet.new(& &1.role_id)
    end
  end

  @doc false
  def privileged_privilege?(_mod, nil), do: false

  def privileged_privilege?(mod, privilege_id) do
    catalogue = source(mod, :privilege)

    catalogue
    |> Ash.Query.filter(id == ^privilege_id)
    |> Ash.Query.select([:resource_name, :access_right])
    |> Ash.read_one!(authorize?: false)
    |> case do
      %{resource_name: name, access_right: verb} ->
        catalogue.privileged?(name, verb, catalogue.privileged_pairs())

      nil ->
        false
    end
  end

  @doc false
  def holder_ids(_mod, nil, _opts), do: []

  def holder_ids(mod, role_id, opts) do
    now = DateTime.utc_now()

    direct =
      mod
      |> source(:user_role)
      |> Ash.Query.filter(role_id == ^role_id and (is_nil(valid_until) or valid_until > ^now))
      |> Ash.Query.select([:user_id])
      |> Ash.read!(opts)
      |> Enum.map(& &1.user_id)

    team_ids =
      mod
      |> source(:team_role)
      |> Ash.Query.filter(role_id == ^role_id and (is_nil(valid_until) or valid_until > ^now))
      |> Ash.Query.select([:team_id])
      |> Ash.read!(opts)
      |> Enum.map(& &1.team_id)

    Enum.uniq(direct ++ members(mod, team_ids, opts))
  end

  @doc false
  def role_name(_mod, nil, _opts), do: nil

  def role_name(mod, role_id, opts) do
    mod
    |> source(:role)
    |> Ash.Query.filter(id == ^role_id)
    |> Ash.Query.select([:name])
    |> Ash.read_one!(opts)
    |> case do
      %{name: name} -> name
      nil -> nil
    end
  end

  defp members(_mod, [], _opts), do: []

  defp members(mod, team_ids, opts) do
    membership = source(mod, :team_membership)

    membership
    |> Ash.Query.filter(team_id in ^Enum.uniq(team_ids))
    |> ActorContext.active_teams(membership)
    |> Ash.Query.select([:user_id])
    |> Ash.read!(opts)
    |> Enum.map(& &1.user_id)
  end

  # The catalogue is the same for every tenant and small: read it and keep the ids of the
  # privileged rows.
  defp privileged_privilege_ids(mod) do
    catalogue = source(mod, :privilege)
    pairs = catalogue.privileged_pairs()

    catalogue
    |> Ash.Query.select([:id, :resource_name, :access_right])
    |> Ash.read!(authorize?: false)
    |> Enum.filter(&catalogue.privileged?(&1.resource_name, &1.access_right, pairs))
    |> Enum.map(& &1.id)
  end

  # The privilege and role resources are this module's own options; the grant rows and
  # team memberships are the ones the host's actor context reads.
  defp source(mod, key) when key in [:privilege, :role], do: Map.fetch!(mod.__sources__(), key)

  defp source(mod, key) do
    mod.__sources__()
    |> Map.fetch!(:actor_context)
    |> then(& &1.__sources__())
    |> Map.fetch!(key)
  end
end
