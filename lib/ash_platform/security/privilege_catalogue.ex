defmodule AshPlatform.Security.PrivilegeCatalogue do
  @moduledoc """
  What the host's privilege catalogue answers about a privilege, by its resource name and
  verb: whether it is reserved for the platform operator, and whether it makes a role that
  holds it privileged.

  The host's privilege resource implements this behaviour; the reads and stamps of this
  package that ask about a privilege call it
  (`AshPlatform.Security.PrivilegedRoles`,
  `AshPlatform.Security.Validations.OperatorPrivilegeNeedsSystemActor`):

      defmodule MyApp.Security.Privilege do
        use MyApp.Resource, domain: MyApp.Security, ownership: :none, tenant?: false
        @behaviour AshPlatform.Security.PrivilegeCatalogue

        @impl true
        def operator_only?(resource_name), do: resource_name in @operator_only

        @impl true
        def privileged_pairs,
          do: AshPlatform.Security.PrivilegeCatalogue.authority_pairs(resources(), [MyApp.Accounts])

        @impl true
        def privileged?(resource_name, verb, pairs \\\\ privileged_pairs()),
          do: operator_only?(resource_name) or MapSet.member?(pairs, {resource_name, verb})
      end

  Which resources are operator-only, and which domains hold who may do what, are the
  host's decisions. `authority_pairs/2` derives the rest from the resources' declarations.

  ## Operator-only

  A resource whose rows belong to no tenant yet carry tenants' content, or whose writes
  reach across tenants, is the platform operator's: a `:global` grant on an untenanted
  resource is the filter `true`, so a tenant's role holding one would reach every tenant's
  rows. No tenant role is auto-granted such a privilege, and only a system actor grants
  one (`AshPlatform.Security.Validations.OperatorPrivilegeNeedsSystemActor`).

  ## Privileged

  A privilege makes the role that holds it privileged when one of these holds:

    * its resource is operator-only, at any verb;
    * its verb reaches an action the resource declares `changes_authority`
      (`AshPlatform.Security.ActionReach`), through
      `AshPlatform.Security.AccessRight.for_action_type/1`;
    * its verb writes (`create`, `write`, `delete`, `assign` or `share`) a resource of a
      domain whose rows are who may do what.

  Derived from declarations, never from a role's name: a renamed role is as privileged as
  it was, and a role called "Administrator" that grants nothing is not.
  """

  alias AshPlatform.Security.{AccessRight, ActionReach}

  @doc "Whether privileges on `resource_name` are reserved for the platform operator."
  @callback operator_only?(resource_name :: String.t()) :: boolean()

  @doc """
  Every `{resource_name, access_right}` pair that is privileged through a resource's
  declarations (`authority_pairs/2`). Operator-only resources need not be listed.
  """
  @callback privileged_pairs() :: MapSet.t({String.t(), atom()})

  @doc """
  Whether a privilege makes the role that holds it privileged. `pairs` is
  `privileged_pairs/0`, passed when many privileges are asked about at once.
  """
  @callback privileged?(resource_name :: String.t(), access_right :: atom(), pairs :: MapSet.t()) ::
              boolean()

  @writing_verbs [:create, :write, :delete, :assign, :share]

  @doc "The verbs that write: on a resource of an authority domain, each is privileged."
  @spec writing_verbs() :: [atom()]
  def writing_verbs, do: @writing_verbs

  @doc """
  The `{resource_name, access_right}` pairs over `resources` that are privileged through
  their declarations: every verb that reaches an action the resource declares
  `changes_authority`, and every writing verb on a resource of one of
  `authority_domains`.

  Reads compile-time DSL only, so a host computes it once per node and keeps it.
  """
  @spec authority_pairs([module()], [module()]) :: MapSet.t({String.t(), atom()})
  def authority_pairs(resources, authority_domains) do
    for resource <- resources,
        verb <- privileged_verbs(resource, authority_domains),
        into: MapSet.new(),
        do: {inspect(resource), verb}
  end

  defp privileged_verbs(resource, authority_domains) do
    reaching =
      for name <- ActionReach.changes_authority(resource),
          action = Ash.Resource.Info.action(resource, name),
          not is_nil(action),
          do: AccessRight.for_action_type(action.type)

    writing =
      if Ash.Resource.Info.domain(resource) in authority_domains, do: @writing_verbs, else: []

    Enum.uniq(reaching ++ writing)
  end
end
