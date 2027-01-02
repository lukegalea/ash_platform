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
      `rights_mask` and `inherited_rights_mask`. The memberships have a `team`
      relationship and the role privileges a `role` relationship, which is how the
      context sees whether the team or the role is deleted ("Live rows only" below);
      building raises without them.
    * `:owner_only` — `{module, function}` answering, for a resource's name, whether
      only its owner may reach a row of it: hierarchy security never reaches such a
      resource (`AshPlatform.Security.Checks.HierarchyGrant`). Default: none is.
    * `:user`, `:position` — the host's user and position resources, read by
      hierarchy security (`AshPlatform.Security.Hierarchy`). Needed only when it is on.
    * `:hierarchy` — `{app, key}` of the host's hierarchy security config. Default: off.
    * `:automation_role` — the host resource holding an automation principal's role rows
      (`principal`, `role_id`, `scoping_business_unit_id`, and `valid_until` if it has
      one). Turns on automation principals (below).
    * `:automation_principal` — the host's automation principal struct: it carries its
      own context under the attach key, or resolves to one that grants nothing.
    * `:fields` — extra struct fields the host fills in `extend/3`, as `[name: default]`.
    * `:carried` — which of those an automation principal keeps from the person it acts
      for (`intersect/2`). Default `[]`.

  ### Extending

  The host may define `extend/3` (`extend(context, user, opts)`), called once a person's
  context is built in a tenant, to fill its own `:fields` (one more read each, never in a
  check). Its default returns the context unchanged.

  ## Live rows only

  The actor context reads live roles, teams and assignments only. A row is deleted when its
  resource has an `archived_at` and it is set, whatever the resource's own reads hide.

  | Row | In the context when |
  |---|---|
  | role | it is not deleted, for a person, a team and an automation principal alike |
  | role privilege, share | it is not deleted |
  | role assignment (person, team, automation principal) | it is not deleted, and `valid_until` is unset or later than now |
  | team membership | neither it nor its team is deleted |
  | business unit | it is not deleted: a `:local` or `:deep` grant scoped to a deleted unit reaches no unit. `:basic` and `:global` name no unit, so they stay |

  When these resources are tenant-scoped, a role, a team or a unit is also one of the
  tenant's own: another tenant's row reads as one that is not there.

  There is no start date: an assignment counts from the moment its row exists.

  Deleting a role or a team leaves its assignments and memberships where they are. Restoring
  it makes them count again, for everyone who still has one, so a restore is a grant of
  authority: declare it in `changes_authority:` and revoke first what should not come back.

  Nothing here keeps a last administrator. A tenant that deletes the only role that
  administers it has nobody left who may restore it or assign another; a system actor still
  can, because its authority comes from no role. Refuse that delete in the host's role
  resource if it should not happen.

  A context is not cached by this package: it lives on the actor it was attached to, so a
  delete counts from the next context built. A host that holds an actor for longer than a
  request (a LiveView, a session) builds the context again.

  ## When it cannot be read

  Building raises `AshPlatform.Security.ActorContext.Unavailable` when any of its reads
  fails. A context is whole or there is none: one with a source missing reads exactly like
  the context of somebody who was granted less. A request ends with 503, and nothing is
  authorized or refused on what was left.

  A field of the host's that decides no access may be left out instead: rescue `Unavailable`
  around that one read in `extend/3`, and the context is built with the field's default.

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

  The arithmetic behind that shape lives in `AshPlatform.Security.Grants` as pure
  functions: the fold that applies one role privilege (`apply/5`), and what two contexts
  both allow (`intersect/2`, `both/2`, `reach?/1`, `shared_under/2`). No query, no
  logger, no configuration — the part a policy check reads, and the part that can be
  proven rather than sampled.

  ## Automation principals

  An automation principal has a context of its own, built by `build_automation/2` from
  its role rows exactly as a person's is from theirs, and never a system context: no
  bypass. It runs work a person asked for on `intersect/2` of the two, so it can do only
  what both allow. `automation` names the principal on such a context; every grant path
  for people alone (self-service) reads it and contributes nothing.
  """

  require Ash.Query

  import Ash.Expr, only: [expr: 1]

  alias AshPlatform.Security.AccessRight
  alias AshPlatform.Security.ActorContext.Unavailable
  alias AshPlatform.Security.Grants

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

  Raises `AshPlatform.Security.ActorContext.Unavailable` when one of the reads fails.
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
      |> in_force_if_it_ends(DateTime.utc_now())
      |> read_assignments(mod, tenant)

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
        grants: Grants.intersect(person.grants, automation.grants),
        shared: Grants.shared_under(person.shared, automation.grants),
        automation: name
      )
      |> Map.merge(carried)
    end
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
    |> live()
    # No tenant to scope by: resolving the tenant is the point of the query.
    |> read_one(nil)
    |> case do
      %{organization_id: organization_id} -> organization_id
      nil -> nil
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
    |> read_live(tenant)
    |> Enum.map(& &1.team_id)
  end

  @doc false
  # Also read by `AshPlatform.Security.PrivilegedRoles.holder_ids/2` and
  # `AshPlatform.Security.Hierarchy`, so a team is nobody's in all three while it is archived.
  def active_teams(query, membership) do
    if archivable?(related!(membership, :team)),
      do: Ash.Query.filter(query, exists(team, is_nil(archived_at))),
      else: query
  end

  # The same for a role: archived, it keeps its privileges and assignments, and grants none.
  # Asked of the role privileges, the one read every kind of assignment goes through.
  defp active_roles(query, role_privilege) do
    if archivable?(related!(role_privilege, :role)),
      do: Ash.Query.filter(query, exists(role, is_nil(archived_at))),
      else: query
  end

  # Refused rather than skipped: without the relationship a deleted role or team could not
  # be told from a live one.
  defp related!(resource, name) do
    case Ash.Resource.Info.relationship(resource, name) do
      %{destination: destination} ->
        destination

      nil ->
        raise ArgumentError,
              "#{inspect(resource)} needs a `#{name}` relationship: the actor context reads " <>
                "through it whether the #{name} is deleted"
    end
  end

  defp archivable?(resource),
    do: not is_nil(Ash.Resource.Info.attribute(resource, :archived_at))

  @doc false
  # Archived rows are left out here and not only by the resource's own read, which a host
  # may have exempted.
  def live(%Ash.Query{resource: resource} = query) do
    if archivable?(resource), do: Ash.Query.filter(query, is_nil(archived_at)), else: query
  end

  @doc false
  def read_live(query, tenant), do: query |> live() |> read_all(tenant)

  # Direct roles plus roles held through teams, each with the business unit the grant is
  # scoped to. One query per source rather than per role.
  defp load_role_assignments(_mod, nil, _team_ids, _tenant, _now), do: []

  defp load_role_assignments(mod, user_id, team_ids, tenant, now) do
    sources = mod.__sources__()

    direct =
      sources
      |> Map.fetch!(:user_role)
      |> Ash.Query.filter(user_id == ^user_id)
      |> in_force(now)
      |> read_assignments(mod, tenant)

    via_teams =
      if team_ids == [] do
        []
      else
        sources
        |> Map.fetch!(:team_role)
        |> Ash.Query.filter(team_id in ^team_ids)
        |> in_force(now)
        |> read_assignments(mod, tenant)
      end

    direct ++ via_teams
  end

  # A grant counts while `valid_until` is unset or later than `now`: at the instant itself
  # it is already gone.
  defp in_force(query, now),
    do: Ash.Query.filter(query, is_nil(valid_until) or valid_until > ^now)

  # An automation principal's rows need not have the attribute.
  defp in_force_if_it_ends(%Ash.Query{resource: resource} = query, now) do
    if Ash.Resource.Info.attribute(resource, :valid_until),
      do: in_force(query, now),
      else: query
  end

  # `{role_id, scope}` per assignment. The scope is nil when its business unit is deleted,
  # which a `:local` or `:deep` grant reaches nothing through. Asked in the same query, so
  # that looking costs none.
  defp read_assignments(query, mod, tenant) do
    business_unit = Map.fetch!(mod.__sources__(), :business_unit)

    query
    |> Ash.Query.select([:role_id, :scoping_business_unit_id])
    |> with_live_scope(business_unit, archivable?(business_unit))
    |> read_live(tenant)
    |> Enum.map(fn row ->
      scope = if Map.get(row.calculations, :live_scope?, true), do: row.scoping_business_unit_id
      {row.role_id, scope}
    end)
  end

  defp with_live_scope(query, _business_unit, false), do: query

  defp with_live_scope(query, business_unit, true) do
    live_scope = %Ash.Query.Exists{
      path: [],
      at_path: [],
      resource: business_unit,
      related?: false,
      expr: expr(id == parent(scoping_business_unit_id) and is_nil(archived_at))
    }

    Ash.Query.calculate(query, :live_scope?, :boolean, expr(^live_scope))
  end

  defp build_grants(_mod, [], _tenant), do: %{}

  defp build_grants(mod, assignments, tenant) do
    role_ids = assignments |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

    role_privilege = Map.fetch!(mod.__sources__(), :role_privilege)

    role_privileges =
      role_privilege
      |> Ash.Query.filter(role_id in ^role_ids)
      |> active_roles(role_privilege)
      |> Ash.Query.load(:privilege)
      |> read_live(tenant)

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
        Grants.apply(acc, role_privilege.privilege, role_privilege.depth, scope_bu, subtrees)
    end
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
      |> read_live(tenant)

    case roots do
      [] ->
        %{}

      roots ->
        prefixes = Enum.map(roots, &(&1.path <> "%"))

        descendants =
          business_unit
          |> Ash.Query.filter(fragment("? LIKE ANY (?)", path, ^prefixes))
          |> Ash.Query.select([:id, :path])
          |> read_live(tenant)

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
    |> read_live(tenant)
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
  Reads `query` in `tenant` without authorization, for building a context, or raises
  `AshPlatform.Security.ActorContext.Unavailable`.

  Reads here are structural: they resolve who the actor *is*, and must run before any
  authorization decision can be made. Authorizing them would be circular.

  It never answers `[]` for a read that failed. An empty list says the person has no roles,
  no teams or no shares, and nothing after it could tell that from a read that did not work:
  they would be told they may not do what they may, or shown an empty list as though nothing
  were there. A host's `extend/3` reads its own fields with this too.
  """
  @spec read_all(Ash.Query.t() | module(), Ash.UUID.t() | nil) :: [Ash.Resource.record()]
  def read_all(query, tenant),
    do: query |> Ash.read(authorize?: false, tenant: tenant) |> read!(query)

  @doc false
  # The same for a read of one row: `nil` is a row that is not there, never a failure.
  @spec read_one(Ash.Query.t(), Ash.UUID.t() | nil) :: Ash.Resource.record() | nil
  def read_one(query, tenant),
    do: query |> Ash.read_one(authorize?: false, tenant: tenant) |> read!(query)

  defp read!({:ok, result}, _query), do: result

  defp read!({:error, error}, query) do
    resource = if is_atom(query), do: query, else: query.resource
    raise Unavailable, resource: resource, error: error
  end
end
