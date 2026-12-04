defmodule AshPlatform.Security.ActorContext do
  @moduledoc """
  Everything the policy engine needs about an actor, resolved **once** and carried on
  the actor for the rest of the request.

  ## Why this exists

  Evaluated naively, each of the grant paths wants a query: "which teams am I in?",
  "what is my business unit's subtree?", "which roles do I hold and at what depth?",
  "what has been shared with me?". Run per policy check, per row, that is ruinous, and
  policy checks run on every read of every resource.

  So the rule on this base is absolute: **a policy check never queries.** It reads
  precomputed sets from the context and does set membership. Building the context costs
  about five queries per request no matter how many roles, teams or business units are
  involved; without it the cost scales with rows returned.

  ## The host declares its context

  The context reads the host's own resources, so the host declares the module that
  holds it, naming them:

      defmodule MyApp.Security.ActorContext do
        use AshPlatform.Security.ActorContext,
          business_unit: MyApp.Accounts.BusinessUnit,
          team_membership: MyApp.Accounts.TeamMembership,
          user_role: MyApp.Security.UserRole,
          team_role: MyApp.Security.TeamRole,
          role_privilege: MyApp.Security.RolePrivilege,
          access_grant: MyApp.Security.AccessGrant
      end

      # config/config.exs
      config :ash_platform, actor_context: MyApp.Security.ActorContext

  The `use` defines the struct (`%MyApp.Security.ActorContext{}`) and its functions:
  `system/1`, `for_actor/2`, `build/2`, `grant/3`, `shared_record_ids/3`, `tenant/1`,
  `attach/2`, `team_ids_for/2`, and, with `:automation_role`, `build_automation/2` and
  `intersect/2`. The checks of this package find it through the `:actor_context`
  config, and only to build a context for an actor that arrives without one.

  ### Options

    * `:business_unit`, `:team_membership`, `:user_role`, `:team_role`,
      `:role_privilege`, `:access_grant` — the host resources the grants are read from.
      Required. Their shapes are the ones the base's security model gives them:
      a business unit has `id`, `organization_id` and a materialised `path`; a role row
      has `role_id`, `scoping_business_unit_id` and `valid_until`; a role privilege has
      `role_id`, `depth` and a `privilege` relationship with `resource_name` and
      `access_right`; an access grant has `principal_id`, `resource_name`, `record_id`,
      `rights_mask` and `inherited_rights_mask`.
    * `:owner_only` — `{module, function}` answering, for a resource's name, whether
      only its owner may reach a row of it: hierarchy security never reaches such a
      resource (`AshPlatform.Security.Checks.HierarchyGrant`). Default: none is.
    * `:user`, `:position` — the host's user and position resources, read by
      hierarchy security (`AshPlatform.Security.Hierarchy`). Needed only when it is on.
    * `:hierarchy` — `{app, key}` of the host's hierarchy security config. Default: off.
    * `:automation_role` — the host resource holding an automation principal's role rows
      (`principal`, `role_id`, `scoping_business_unit_id`). Turns on automation
      principals (below).
    * `:automation_principal` — the host's automation principal struct: it carries its
      own context under the attach key, or resolves to one that grants nothing.
    * `:fields` — extra struct fields the host fills in `extend/3`, as `[name: default]`.
    * `:carried` — which of those an automation principal keeps from the person it acts
      for (`intersect/2`). Default `[]`.

  ### Extending

  The host may define `extend/3` (`extend(context, user, opts)`), called once a person's
  context is built in a tenant, to fill its own `:fields` (one more read each, never in a
  check). Its default returns the context unchanged.

  ## The shape of a grant

  The useful precomputed form is, per `(resource, verb)`, an
  `AshPlatform.Security.ActorContext.Grant`:

      %Grant{
        global?: false,              # authorize everything
        basic?: true,                # records I own, or my teams own
        business_unit_ids: MapSet    # local units + expanded deep subtrees
      }

  Collapsing `:local` and `:deep` into one id set at build time is the key move.
  `:local` contributes one business unit; `:deep` contributes a whole subtree; by the
  time a check runs, both are just "is the record's owning business unit in this set?":
  one `MapSet.member?/2`, or one `IN (...)` when pushed into SQL.

  ## Automation principals

  An automation principal has a context of its own, built by `build_automation/2` from
  its role rows exactly as a person's is from theirs, and never a system context: no
  bypass. It runs work a person asked for on `intersect/2` of the two, so it can do only
  what both allow. `automation` names the principal on such a context; every grant path
  for people alone (self-service) reads it and contributes nothing.
  """

  require Ash.Query
  require Logger

  alias AshPlatform.Security.AccessRight

  @attach_key :__ash_platform_context__

  @core_fields [
    user_id: nil,
    organization_id: nil,
    business_unit_id: nil,
    team_ids: [],
    principal_ids: [],
    grants: %{},
    shared: %{},
    hierarchy: nil,
    system?: false,
    automation: nil
  ]

  defmodule Grant do
    @moduledoc "Precomputed reach for one `(resource, verb)` pair."
    defstruct global?: false, basic?: false, business_unit_ids: MapSet.new()

    @type t :: %__MODULE__{
            global?: boolean(),
            basic?: boolean(),
            business_unit_ids: MapSet.t(Ash.UUID.t())
          }
  end

  @typedoc "A host's context struct: the core fields plus whatever the host declared."
  @type t :: %{
          required(:__struct__) => module(),
          required(:user_id) => Ash.UUID.t() | nil,
          required(:organization_id) => Ash.UUID.t() | nil,
          required(:business_unit_id) => Ash.UUID.t() | nil,
          required(:team_ids) => [Ash.UUID.t()],
          required(:principal_ids) => [Ash.UUID.t()],
          required(:grants) => %{{String.t(), atom()} => Grant.t()},
          required(:shared) => %{{String.t(), atom()} => MapSet.t(Ash.UUID.t())},
          required(:hierarchy) => AshPlatform.Security.Hierarchy.t() | nil,
          required(:system?) => boolean(),
          required(:automation) => atom() | nil,
          optional(atom()) => term()
        }

  @doc "The key an actor carries its context under (`attach/2`)."
  @spec attach_key() :: atom()
  def attach_key, do: @attach_key

  @doc "The host's context module, from `config :ash_platform, :actor_context`."
  @spec module() :: module()
  def module do
    case Application.get_env(:ash_platform, :actor_context) do
      nil ->
        raise ArgumentError,
              "config :ash_platform, :actor_context is not set; it names the host module " <>
                "that uses AshPlatform.Security.ActorContext"

      module ->
        module
    end
  end

  @doc """
  The context of `actor`: the one it carries, itself when it is a context, or the host's
  `for_actor/2` otherwise (which builds one, and so queries; never from a check that
  holds a context already).
  """
  @spec of(term(), keyword()) :: t()
  def of(actor, opts \\ []) do
    cond do
      context?(actor) -> actor
      context = attached(actor) -> context
      true -> module().for_actor(actor, opts)
    end
  end

  @doc "The context an actor carries, or nil. Never builds one."
  @spec attached(term()) :: t() | nil
  def attached(%{@attach_key => context}), do: context
  def attached(_actor), do: nil

  @doc """
  Whether `actor` is an automation principal: the host's automation principal struct, or
  a context (carried or bare) naming one. Never builds a context.

  The struct decides first. A principal is one whatever context it carries: one acting
  with a person's whole context attached (no `automation` named on it) is still a
  principal, and still never reaches a `human_only` action.
  """
  @spec automation?(term()) :: boolean()
  def automation?(actor) do
    cond do
      automation_principal?(actor) -> true
      context?(actor) -> not is_nil(actor.automation)
      context = attached(actor) -> not is_nil(context.automation)
      true -> false
    end
  end

  defp automation_principal?(%{__struct__: struct}) do
    case Application.get_env(:ash_platform, :actor_context) do
      nil -> false
      module -> struct == Map.get(module.__sources__(), :automation_principal)
    end
  end

  defp automation_principal?(_actor), do: false

  @doc "Whether `term` is a host context struct."
  @spec context?(term()) :: boolean()
  def context?(%{__struct__: struct}) when is_atom(struct),
    do: function_exported?(struct, :__ash_platform_context__, 0)

  def context?(_term), do: false

  @doc "The precomputed grant for a `(resource, verb)`, or an empty grant."
  @spec grant(t(), module() | String.t(), atom()) :: Grant.t()
  def grant(context, resource, verb) do
    Map.get(context.grants, {resource_name(resource), verb}, %Grant{})
  end

  @doc """
  Record ids of `resource` explicitly shared with this actor, granting `verb`.

  Returns a list because it is destined for an `IN (...)` filter. Sharing is meant to be
  exceptional; if this list is routinely large, the access should be a role, not a pile
  of shares.
  """
  @spec shared_record_ids(t(), module() | String.t(), atom()) :: [Ash.UUID.t()]
  def shared_record_ids(context, resource, verb) do
    context.shared
    |> Map.get({resource_name(resource), verb}, MapSet.new())
    |> MapSet.to_list()
  end

  @doc "Attaches a context to an actor so it travels with it."
  @spec attach(map(), t()) :: map()
  def attach(actor, context), do: Map.put(actor, @attach_key, context)

  defp resource_name(resource) when is_atom(resource), do: inspect(resource)
  defp resource_name(resource) when is_binary(resource), do: resource

  @doc false
  def __core_fields__, do: @core_fields

  @doc false
  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      @ash_platform_sources Map.new(opts)

      defstruct AshPlatform.Security.ActorContext.__core_fields__() ++
                  Keyword.get(opts, :fields, [])

      @type t :: AshPlatform.Security.ActorContext.t()

      @typedoc "An actor with its context attached (`attach/2`)."
      @type actor :: %{optional(atom()) => term()}

      @doc false
      def __ash_platform_context__, do: true

      @doc false
      def __sources__, do: @ash_platform_sources

      @doc """
      A context granting everything, for non-human actors.

      System actors bypass the role model rather than being given a superuser role: a
      role would show up as something an administrator could edit or revoke, and revoking
      it would break background processing in a way that looks like a permissions bug.
      """
      def system(organization_id \\ nil),
        do: %__MODULE__{system?: true, organization_id: organization_id}

      @doc """
      The context of `actor`: the one it carries, or one built for it. Idempotent.

      A privileged system actor gets `system/1` in `opts[:tenant]`; an unprivileged one
      and `nil` get an empty context; an automation principal gets a context naming it;
      a person gets `build/2`. A context passed in is returned as it is.
      """
      def for_actor(actor, opts \\ []),
        do: AshPlatform.Security.ActorContext.for_actor(__MODULE__, actor, opts)

      @doc "Resolves a person's full context. See `AshPlatform.Security.ActorContext.build/3`."
      def build(user, opts \\ []),
        do: AshPlatform.Security.ActorContext.build(__MODULE__, user, opts)

      @doc "The ids of the teams `user_id` belongs to in `tenant`: one query."
      def team_ids_for(user_id, tenant),
        do: AshPlatform.Security.ActorContext.load_team_ids(__MODULE__, user_id, tenant)

      @doc """
      The tenant an actor belongs to, without querying when it carries a context.

      Call this rather than reaching for `actor.organization_id`: not every actor
      resource has that attribute.
      """
      def tenant(actor), do: for_actor(actor).organization_id

      defdelegate grant(context, resource, verb), to: AshPlatform.Security.ActorContext

      defdelegate shared_record_ids(context, resource, verb),
        to: AshPlatform.Security.ActorContext

      defdelegate attach(actor, context), to: AshPlatform.Security.ActorContext

      if Map.has_key?(@ash_platform_sources, :automation_role) do
        @doc "See `AshPlatform.Security.ActorContext.build_automation/3`."
        def build_automation(name, tenant),
          do: AshPlatform.Security.ActorContext.build_automation(__MODULE__, name, tenant)

        @doc "See `AshPlatform.Security.ActorContext.intersect/2`."
        defdelegate intersect(person, automation), to: AshPlatform.Security.ActorContext
      end

      @doc """
      Fills the host's own fields once a person's context is built in a tenant. The
      default returns it unchanged.
      """
      def extend(context, _user, _opts), do: context

      defoverridable extend: 3
    end
  end

  # --- building ---------------------------------------------------------------

  @doc false
  def for_actor(mod, actor, opts) do
    if context?(actor), do: actor, else: resolve(mod, actor, opts)
  end

  # Clause order mirrors what each actor kind is entitled to: a system actor bypasses,
  # an unprivileged one resolves to nothing, an automation principal carries its own,
  # anything else is a person whose context is built from grant rows.
  defp resolve(mod, %AshPlatform.SystemActor{} = actor, opts) do
    if AshPlatform.SystemActor.privileged?(actor),
      do: mod.system(opts[:tenant]),
      else: struct(mod)
  end

  defp resolve(mod, nil, _opts), do: struct(mod)

  defp resolve(mod, %{__struct__: struct} = actor, opts) when is_atom(struct) do
    case attached(actor) do
      nil ->
        if struct == Map.get(mod.__sources__(), :automation_principal),
          do: struct(mod, automation: Map.get(actor, :name)),
          else: build(mod, actor, opts)

      context ->
        context
    end
  end

  defp resolve(mod, _other, _opts), do: struct(mod)

  @doc """
  Resolves a person's full authorization context. Roughly five queries, independent of
  how many roles or business units are involved.

  A person who resolves to no tenant (no business unit, and none passed in
  `opts[:tenant]`) gets a context with no tenant and no grants, and nothing is read for
  them. Their roles, teams and shares are rows of some tenant, and a read with no tenant
  spans every tenant, so reading them would hand this person whatever any tenant had
  granted them.

  `opts[:now]` is the instant a role row's `valid_until` is compared against.
  """
  @spec build(module(), map(), keyword()) :: t()
  def build(mod, user, opts \\ []) do
    user_id = Map.get(user, :id)
    business_unit_id = Map.get(user, :owning_business_unit_id)

    case opts[:tenant] || Map.get(user, :organization_id) || tenant_of(mod, business_unit_id) do
      nil -> no_tenant(mod, user_id, business_unit_id)
      tenant -> build_in(mod, user, user_id, business_unit_id, tenant, opts)
    end
  end

  # Who the person is, and nothing they may do: every grant path is a tenant's rows, and
  # there is no tenant to read them in.
  defp no_tenant(mod, user_id, business_unit_id) do
    struct(mod,
      user_id: user_id,
      business_unit_id: business_unit_id,
      principal_ids: Enum.reject([user_id], &is_nil/1)
    )
  end

  defp build_in(mod, user, user_id, business_unit_id, tenant, opts) do
    team_ids = load_team_ids(mod, user_id, tenant)
    principal_ids = [user_id | team_ids] |> Enum.reject(&is_nil/1)

    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    role_assignments = load_role_assignments(mod, user_id, team_ids, tenant, now)

    mod
    |> struct(
      user_id: user_id,
      organization_id: tenant,
      business_unit_id: business_unit_id,
      team_ids: team_ids,
      principal_ids: principal_ids,
      grants: build_grants(mod, role_assignments, tenant),
      shared: load_shared(mod, principal_ids, tenant),
      # Costs nothing when hierarchy security is off: resolve/3 returns an empty struct
      # without querying.
      hierarchy: AshPlatform.Security.Hierarchy.resolve(mod, user, tenant),
      system?: false
    )
    |> mod.extend(user, Keyword.put(opts, :tenant, tenant))
  end

  @doc """
  Builds the context of the automation principal `name` in `tenant`, from its role rows,
  the way `build/3` builds a person's from theirs. It has no user, teams, shares or
  hierarchy, and is never a system context. With no rows it grants nothing. Without a
  tenant it grants nothing: a principal's roles are a tenant's decision.
  """
  @spec build_automation(module(), atom(), Ash.UUID.t() | nil) :: t()
  def build_automation(mod, name, nil) when is_atom(name), do: struct(mod, automation: name)

  def build_automation(mod, name, tenant) when is_atom(name) do
    assignments =
      mod.__sources__()
      |> Map.fetch!(:automation_role)
      |> Ash.Query.filter(principal == ^name)
      |> Ash.Query.select([:role_id, :scoping_business_unit_id])
      |> read_all(tenant)
      |> Enum.map(&{&1.role_id, &1.scoping_business_unit_id})

    struct(mod,
      automation: name,
      organization_id: tenant,
      grants: build_grants(mod, assignments, tenant)
    )
  end

  @doc """
  The context for an automation principal acting for a person: only what **both** the
  person's context and the principal's allow.

  Per `(resource, verb)`, where one side reaches every record (`:global`), the other
  side's reach is the answer; otherwise the business units both reach, and the records
  the person owns only when both hold `:basic`. A principal's `:basic` grant is read
  relative to the person it acts for, as a person's is relative to themselves. A record
  shared with the person stays reachable only where the principal's grant on it is
  `:global`. Where the two reach a record by different routes (the person by ownership,
  the principal by business unit) the record is left out: the result may refuse
  something both would allow, never the reverse.

  The result keeps the person's identity (user, teams, business unit), which is what
  ownership is measured against, and the host fields the host lists in `:carried`, and
  names the principal in `automation`. It has no reporting chain, and every other host
  field is at its default.

  Contexts for different tenants intersect to nothing.
  """
  @spec intersect(t(), t()) :: t()
  def intersect(%{__struct__: mod} = person, %{automation: name} = automation)
      when not is_nil(name) do
    if person.system? or automation.system? or
         person.organization_id != automation.organization_id do
      struct(mod, automation: name)
    else
      carried = Map.take(person, Map.get(mod.__sources__(), :carried, []))

      mod
      |> struct(
        user_id: person.user_id,
        organization_id: person.organization_id,
        business_unit_id: person.business_unit_id,
        team_ids: person.team_ids,
        principal_ids: person.principal_ids,
        grants: intersect_grants(person.grants, automation.grants),
        shared: shared_under(person.shared, automation.grants),
        automation: name
      )
      |> Map.merge(carried)
    end
  end

  defp intersect_grants(a, b) do
    for {key, ga} <- a,
        gb = Map.get(b, key),
        gb != nil,
        grant = both(ga, gb),
        reach?(grant),
        into: %{},
        do: {key, grant}
  end

  defp both(%Grant{global?: true}, other), do: other
  defp both(other, %Grant{global?: true}), do: other

  defp both(a, b) do
    %Grant{
      basic?: a.basic? and b.basic?,
      business_unit_ids: MapSet.intersection(a.business_unit_ids, b.business_unit_ids)
    }
  end

  defp reach?(%Grant{global?: global, basic?: basic, business_unit_ids: ids}),
    do: global or basic or MapSet.size(ids) > 0

  defp shared_under(shared, grants) do
    for {key, ids} <- shared,
        match?(%Grant{global?: true}, Map.get(grants, key)),
        into: %{},
        do: {key, ids}
  end

  # --- loading ----------------------------------------------------------------

  # A user need not carry the tenant: one scoped by the business unit that owns them has
  # no `organization_id`, so the tenant is read through that unit.
  #
  # Nil is the dangerous answer rather than a loud one. With `global? true` multitenancy
  # a nil tenant is *accepted*: reads silently span every tenant. One query per request,
  # resolved once here, is what stops that.
  defp tenant_of(_mod, nil), do: nil

  defp tenant_of(mod, business_unit_id) do
    mod.__sources__()
    |> Map.fetch!(:business_unit)
    |> Ash.Query.filter(id == ^business_unit_id)
    |> Ash.Query.select([:organization_id])
    # No tenant to scope by: resolving the tenant is the point of the query.
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %{organization_id: organization_id}} -> organization_id
      _ -> nil
    end
  end

  @doc false
  def load_team_ids(_mod, nil, _tenant), do: []

  # A deleted team is archived and keeps its memberships and role rows, so that a restore
  # brings it back whole; while it is archived it is no team of anyone's, and grants
  # nothing.
  def load_team_ids(mod, user_id, tenant) do
    membership = Map.fetch!(mod.__sources__(), :team_membership)

    membership
    |> Ash.Query.filter(user_id == ^user_id)
    |> active_teams(membership)
    |> Ash.Query.select([:team_id])
    |> read_all(tenant)
    |> Enum.map(& &1.team_id)
  end

  @doc false
  # Also read by `AshPlatform.Security.PrivilegedRoles.holder_ids/2`, which counts who
  # holds a role exactly as the context does.
  def active_teams(query, membership) do
    team = Ash.Resource.Info.relationship(membership, :team)

    if team && Ash.Resource.Info.attribute(team.destination, :archived_at),
      do: Ash.Query.filter(query, exists(team, is_nil(archived_at))),
      else: query
  end

  # Direct roles plus roles held through teams, each with the business unit the grant is
  # scoped to. One query per source rather than per role. A grant counts while
  # `valid_until` is unset or later than `now`: at the instant itself it is already gone.
  defp load_role_assignments(_mod, nil, _team_ids, _tenant, _now), do: []

  defp load_role_assignments(mod, user_id, team_ids, tenant, now) do
    sources = mod.__sources__()

    direct =
      sources
      |> Map.fetch!(:user_role)
      |> Ash.Query.filter(user_id == ^user_id and (is_nil(valid_until) or valid_until > ^now))
      |> Ash.Query.select([:role_id, :scoping_business_unit_id])
      |> read_all(tenant)

    via_teams =
      if team_ids == [] do
        []
      else
        sources
        |> Map.fetch!(:team_role)
        |> Ash.Query.filter(team_id in ^team_ids and (is_nil(valid_until) or valid_until > ^now))
        |> Ash.Query.select([:role_id, :scoping_business_unit_id])
        |> read_all(tenant)
      end

    Enum.map(direct ++ via_teams, &{&1.role_id, &1.scoping_business_unit_id})
  end

  defp build_grants(_mod, [], _tenant), do: %{}

  defp build_grants(mod, assignments, tenant) do
    role_ids = assignments |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

    role_privileges =
      mod.__sources__()
      |> Map.fetch!(:role_privilege)
      |> Ash.Query.filter(role_id in ^role_ids)
      |> Ash.Query.load(:privilege)
      |> read_all(tenant)

    by_role = Enum.group_by(role_privileges, & &1.role_id)

    # Expand every :deep grant's subtree in ONE query rather than per grant.
    deep_scopes =
      for {role_id, scope_bu} <- assignments,
          rp <- Map.get(by_role, role_id, []),
          rp.depth == :deep,
          not is_nil(scope_bu),
          do: scope_bu

    subtrees = load_subtrees(mod, Enum.uniq(deep_scopes), tenant)

    for {role_id, scope_bu} <- assignments,
        role_privilege <- Map.get(by_role, role_id, []),
        not is_nil(role_privilege.privilege),
        reduce: %{} do
      acc ->
        apply_grant(acc, role_privilege.privilege, role_privilege.depth, scope_bu, subtrees)
    end
  end

  defp apply_grant(acc, privilege, depth, scope_bu, subtrees) do
    key = {privilege.resource_name, privilege.access_right}
    grant = Map.get(acc, key, %Grant{})

    grant =
      case depth do
        :global ->
          %{grant | global?: true}

        :deep ->
          ids = Map.get(subtrees, scope_bu, MapSet.new())
          %{grant | business_unit_ids: MapSet.union(grant.business_unit_ids, ids)}

        :local ->
          if scope_bu,
            do: %{grant | business_unit_ids: MapSet.put(grant.business_unit_ids, scope_bu)},
            else: grant

        :basic ->
          %{grant | basic?: true}

        _ ->
          grant
      end

    Map.put(acc, key, grant)
  end

  defp load_subtrees(_mod, [], _tenant), do: %{}

  defp load_subtrees(mod, business_unit_ids, tenant) do
    business_unit = Map.fetch!(mod.__sources__(), :business_unit)

    # Resolve each root's path, then fetch every descendant of any of them in a single
    # prefix-matching query, and partition the results back by root.
    roots =
      business_unit
      |> Ash.Query.filter(id in ^business_unit_ids)
      |> Ash.Query.select([:id, :path])
      |> read_all(tenant)

    case roots do
      [] ->
        %{}

      roots ->
        prefixes = Enum.map(roots, &(&1.path <> "%"))

        descendants =
          business_unit
          |> Ash.Query.filter(fragment("? LIKE ANY (?)", path, ^prefixes))
          |> Ash.Query.select([:id, :path])
          |> read_all(tenant)

        Map.new(roots, fn root ->
          ids =
            descendants
            |> Enum.filter(&String.starts_with?(&1.path, root.path))
            |> MapSet.new(& &1.id)

          {root.id, ids}
        end)
    end
  end

  @doc false
  def load_shared(_mod, [], _tenant), do: %{}

  def load_shared(mod, principal_ids, tenant) do
    mod.__sources__()
    |> Map.fetch!(:access_grant)
    |> Ash.Query.filter(principal_id in ^principal_ids)
    |> read_all(tenant)
    |> Enum.reduce(%{}, fn grant, acc ->
      mask = Bitwise.bor(grant.rights_mask || 0, grant.inherited_rights_mask || 0)

      mask
      |> AccessRight.from_mask()
      |> Enum.reduce(acc, fn verb, acc ->
        Map.update(
          acc,
          {grant.resource_name, verb},
          MapSet.new([grant.record_id]),
          &MapSet.put(&1, grant.record_id)
        )
      end)
    end)
  end

  @doc """
  Reads `query` in `tenant` without authorization, for building a context.

  Reads here are structural: they resolve who the actor *is*, and must run before any
  authorization decision can be made. Authorizing them would be circular.

  A failure degrades to "no access" rather than crashing the request, which is the
  right direction to fail. But it is LOUD: an empty context is indistinguishable from a
  user who genuinely has no roles, so a swallowed error would present as a mystifying
  permissions complaint and nothing in the logs.
  """
  @spec read_all(Ash.Query.t() | module(), Ash.UUID.t() | nil) :: [Ash.Resource.record()]
  def read_all(query, tenant) do
    case Ash.read(query, authorize?: false, tenant: tenant) do
      {:ok, results} ->
        results

      {:error, error} ->
        resource = if is_atom(query), do: query, else: query.resource

        Logger.error("""
        ActorContext could not resolve #{inspect(resource)}; the actor will \
        be treated as having no access from this source.

        #{Exception.message(error)}\
        """)

        []
    end
  end
end
