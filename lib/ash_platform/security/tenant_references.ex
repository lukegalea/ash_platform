defmodule AshPlatform.Security.TenantReferences do
  @moduledoc """
  Which columns of a host's resources refer to another row, and which rows are a tenant's:
  what `AshPlatform.Changes.OwnTenantReferences` needs to keep a person's references in their
  own tenant.

  The grant union says who may write a row, and the data layer whose row it is. Neither looks
  at the ids written into it, and a foreign key asks only whether the row exists. So a person
  allowed to write a row of their own could name another tenant's in it.

  The host declares the module and names it on its base:

      defmodule MyApp.TenantReferences do
        use AshPlatform.Security.TenantReferences,
          business_unit: MyApp.Accounts.BusinessUnit,
          team: MyApp.Accounts.Team,
          user: MyApp.Accounts.User
      end

      defmodule MyApp.Resource do
        use AshPlatform.Resource, tenant_references: MyApp.TenantReferences
      end

  ## What refers to a row

  `references/1` reads it from the resource. Nothing is declared per resource:

  | Column | Refers to |
  |---|---|
  | the source of a `belongs_to` | its destination |
  | `owning_business_unit_id`, `owning_team_id`, `owning_user_id` | `:business_unit`, `:team`, `:user`. The base's own columns, which are not relationships |
  | `owner_id` beside an `owner_type`, `principal_id` beside a `principal_type` (`AshPlatform.Types.OwnerType`) | `:user` or `:team`, as the type says |
  | `record_id` beside a `resource_name` | a row of the resource it names |
  | `organization_id` on a resource that is not tenant-scoped | the tenant itself |
  | a name in `:columns` | the resource given with it: `columns: [document_id: MyApp.Document]` |

  ## Whose a row is

  A tenant-scoped row is a tenant's when the data layer finds it there. For any other the host
  answers `c:tenant_filter/2`: an expression true of the tenant's rows, or nil where nothing
  says whose a row is. The default reads `organization_id` where the resource has one. A host
  whose people belong to a tenant through their business unit overrides it:

      @impl true
      def tenant_filter(MyApp.Accounts.User, tenant) do
        expr(
          exists(BusinessUnit, id == parent(owning_business_unit_id) and organization_id == ^tenant)
        )
      end

      def tenant_filter(resource, tenant), do: super(resource, tenant)
  """

  alias Ash.Resource.Info

  @typedoc """
  What a column refers to: a resource; a person or a team, by the column naming which; a row
  of the resource a column names; or the tenant itself.
  """
  @type target :: module() | {:principal, atom()} | {:named_by, atom()} | :tenant

  @doc "The columns of `resource` that refer to a row, and what each refers to."
  @callback references(resource :: module()) :: %{atom() => target()}

  @doc "An expression true of `tenant`'s rows of a resource that is not tenant-scoped, or nil."
  @callback tenant_filter(resource :: module(), tenant :: term()) :: term() | nil

  @doc """
  Tenants beside the writer's own whose rows of `resource` anyone may refer to, such as the one
  that holds a baseline every tenant uses. Default: none.
  """
  @callback shared_tenants(resource :: module()) :: [term()]

  @doc """
  Whether this write may name a row of any tenant in `column`, such as an operator placing a
  person who is in no tenant yet. The row must still exist. Default: never.
  """
  @callback any_tenant?(changeset :: Ash.Changeset.t(), column :: atom(), actor :: term()) ::
              boolean()

  @doc "The host's `:user` and `:team` resources."
  @callback __principals__() :: %{user: module() | nil, team: module() | nil}

  defmacro __using__(opts) do
    quote do
      @behaviour AshPlatform.Security.TenantReferences

      require Ash.Expr
      import Ash.Expr, only: [expr: 1]

      @ash_platform_references unquote(opts)

      @impl true
      def references(resource),
        do: AshPlatform.Security.TenantReferences.references(resource, @ash_platform_references)

      @impl true
      def tenant_filter(resource, tenant),
        do: AshPlatform.Security.TenantReferences.tenant_filter(resource, tenant)

      @impl true
      def shared_tenants(_resource), do: []

      @impl true
      def any_tenant?(_changeset, _column, _actor), do: false

      @impl true
      def __principals__ do
        %{user: @ash_platform_references[:user], team: @ash_platform_references[:team]}
      end

      defoverridable references: 1, tenant_filter: 2, shared_tenants: 1, any_tenant?: 3
    end
  end

  @owning [
    owning_business_unit_id: :business_unit,
    owning_team_id: :team,
    owning_user_id: :user
  ]

  @principals [owner_id: :owner_type, principal_id: :principal_type]

  @doc false
  def references(resource, opts) do
    owning = for {column, kind} <- @owning, target = opts[kind], do: {column, target}

    (owning ++
       Keyword.get(opts, :columns, []) ++
       principals(resource) ++ named(resource) ++ tenant(resource))
    |> Enum.filter(fn {column, _target} -> Info.attribute(resource, column) end)
    |> Map.new()
    |> Map.merge(belongs_to(resource))
  end

  @doc false
  def tenant_filter(resource, tenant) do
    require Ash.Expr

    if Info.attribute(resource, :organization_id),
      do: Ash.Expr.expr(organization_id == ^tenant)
  end

  defp belongs_to(resource) do
    for %{type: :belongs_to} = relationship <- Info.relationships(resource), into: %{} do
      {relationship.source_attribute, relationship.destination}
    end
  end

  defp principals(resource) do
    for {column, type} <- @principals,
        match?(%{type: AshPlatform.Types.OwnerType}, Info.attribute(resource, type)),
        do: {column, {:principal, type}}
  end

  defp named(resource) do
    if Info.attribute(resource, :resource_name),
      do: [record_id: {:named_by, :resource_name}],
      else: []
  end

  defp tenant(resource),
    do: if(Info.multitenancy_strategy(resource), do: [], else: [organization_id: :tenant])
end
