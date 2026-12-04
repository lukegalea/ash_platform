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

  ## The catalogue is derived, not authored

  Privilege rows describe the software, the same for every tenant, so they are derived
  from the resources the host governs (`desired_privileges/2`) rather than written by
  hand: one per `(resource, verb)`, plus one `:read` per secured column, keyed
  `"<Resource>#<field>"`. Each row records which depths are legal for it, from the
  resource's ownership model (`legal_depths/1`): a grant at a depth the model cannot reach
  would reach nothing while looking like a restriction. Hand-maintaining the list would let
  it drift, and the dangerous drift is a missing privilege, which silently makes some
  access ungrantable.

  The host names the resources: `platform_resources/2` gives every resource on the base in
  its domains, plus any it governs that are not on the base (an append-only log whose
  reads still need a grant).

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
  alias AshPlatform.Security.Checks.RoleGrant

  @doc "Whether privileges on `resource_name` are reserved for the platform operator."
  @callback operator_only?(resource_name :: String.t()) :: boolean()

  @doc """
  Whether privileges on `resource_name` are owner-only: grantable at `:basic` and no wider,
  whatever the resource's ownership model would otherwise allow.
  """
  @callback owner_only?(resource_name :: String.t()) :: boolean()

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

  @doc """
  The resources the catalogue covers: every resource in `domains` on the base (carrying
  the `platform` section), plus `extra`, the resources the host governs that are not on
  the base. Sorted by name, without duplicates.
  """
  @spec platform_resources([module()], [module()]) :: [module()]
  def platform_resources(domains, extra \\ []) do
    domains
    |> Enum.flat_map(&Ash.Domain.Info.resources/1)
    |> Enum.filter(&platform_resource?/1)
    |> Enum.concat(extra)
    |> Enum.uniq()
    |> Enum.sort_by(&inspect/1)
  end

  @doc "Whether `resource` is on the base: it carries the `platform` section."
  @spec platform_resource?(module()) :: boolean()
  def platform_resource?(resource), do: AshPlatform.SystemAttributes in Spark.extensions(resource)

  @doc """
  The ownership model of `resource`: its `platform` section's, or `:none` for a resource
  that is not on the base, which has no ownership columns, so that only a tenant-wide
  grant means anything on it.
  """
  @spec ownership(module()) :: atom()
  def ownership(resource) do
    if platform_resource?(resource),
      do: Spark.Dsl.Extension.get_opt(resource, [:platform], :ownership, :user_owned),
      else: :none
  end

  @doc """
  Which depths are legal for a resource with the given ownership model.

    * `:user_owned` supports all four.
    * `:business_owned` has no owner, so `:basic` is meaningless: `:local`, `:deep`,
      `:global`.
    * `:organization_owned` and `:none` support only `:global`: the user can do the
      operation or cannot.
    * `:owner_only` (an owner-only resource, whatever its model) supports `:basic` alone.
  """
  @spec legal_depths(atom()) :: [atom()]
  def legal_depths(:user_owned), do: [:basic, :local, :deep, :global]
  def legal_depths(:owner_only), do: [:basic]
  def legal_depths(:business_owned), do: [:local, :deep, :global]
  def legal_depths(:organization_owned), do: [:global]
  def legal_depths(:none), do: [:global]

  @doc """
  The legal depths for privileges on `resource` with the given ownership model:
  `legal_depths/1`, narrowed to `:basic` when `catalogue` says the resource is owner-only.
  """
  @spec legal_depths_for(module(), module(), atom()) :: [atom()]
  def legal_depths_for(catalogue, resource, ownership) do
    if catalogue.owner_only?(inspect(resource)),
      do: legal_depths(:owner_only),
      else: legal_depths(ownership)
  end

  @doc """
  The widest depth a privilege can be granted at (`:global` down to `:basic`), or nil if
  none: what a role meant to reach everything is granted.
  """
  @spec widest_depth(%{
          required(:can_be_global) => boolean(),
          required(:can_be_deep) => boolean(),
          required(:can_be_local) => boolean(),
          required(:can_be_basic) => boolean(),
          optional(atom()) => term()
        }) :: atom() | nil
  def widest_depth(privilege) do
    cond do
      privilege.can_be_global -> :global
      privilege.can_be_deep -> :deep
      privilege.can_be_local -> :local
      privilege.can_be_basic -> :basic
      true -> nil
    end
  end

  @doc """
  The resource a privilege's `resource_name` belongs to: the name itself, or, for a
  secured column's privilege (`"MyApp.Credential#number"`), the part before `#`. A
  column's privilege is operator-only or owner-only exactly when its resource's is.
  """
  @spec base_resource_name(String.t()) :: String.t()
  def base_resource_name(resource_name) when is_binary(resource_name),
    do: resource_name |> String.split("#", parts: 2) |> hd()

  @doc ~S(A privilege's name, Dataverse style: `prvReadTeam` for `:read` on `MyApp.Team`.)
  @spec privilege_name(module(), atom()) :: String.t()
  def privilege_name(resource, verb) do
    entity = resource |> Module.split() |> List.last()
    "prv#{verb |> to_string() |> Macro.camelize()}#{entity}"
  end

  @doc """
  The privilege rows `resources` define, as attribute maps (`resource_name`,
  `access_right`, `name` and the four `can_be_*` flags): one per verb
  (`AshPlatform.Security.AccessRight.verbs/0`) per resource, and one `:read` per secured
  column, keyed `"<Resource>#<field>"` and named `prvRead<Entity>.<field>`, with its
  resource's legal depths. `catalogue` answers which resources are owner-only.
  """
  @spec desired_privileges(module(), [module()]) :: [map()]
  def desired_privileges(catalogue, resources) do
    for resource <- resources,
        privilege <-
          resource_privileges(catalogue, resource) ++ field_privileges(catalogue, resource),
        do: privilege
  end

  defp resource_privileges(catalogue, resource) do
    for verb <- AccessRight.verbs(),
        do:
          desired_privilege(
            catalogue,
            resource,
            inspect(resource),
            verb,
            privilege_name(resource, verb)
          )
  end

  defp field_privileges(catalogue, resource) do
    for field <- secured_fields(resource) do
      desired_privilege(
        catalogue,
        resource,
        RoleGrant.field_key(resource, field),
        :read,
        "#{privilege_name(resource, :read)}.#{field}"
      )
    end
  end

  defp secured_fields(resource) do
    if platform_resource?(resource),
      do: Spark.Dsl.Extension.get_opt(resource, [:platform], :secured_fields, []),
      else: []
  end

  defp desired_privilege(catalogue, resource, resource_name, verb, name) do
    legal = legal_depths_for(catalogue, resource, ownership(resource))

    %{
      resource_name: resource_name,
      access_right: verb,
      name: name,
      can_be_basic: :basic in legal,
      can_be_local: :local in legal,
      can_be_deep: :deep in legal,
      can_be_global: :global in legal
    }
  end
end
