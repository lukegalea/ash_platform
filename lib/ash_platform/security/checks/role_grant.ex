defmodule AshPlatform.Security.Checks.RoleGrant do
  @moduledoc """
  Grant path 1: `(role, privilege, depth)`.

  Authorizes when the actor holds a role granting the verb this action needs, at
  a depth that reaches this record. Depth resolution:

  | Depth | Reaches |
  |---|---|
  | `:global` | every record in the actor's tenant (see below) |
  | `:deep` / `:local` | `owning_business_unit_id ∈` the precomputed id set |
  | `:basic` | `owner_id` is the actor, or one of the actor's teams |

  `:deep` and `:local` collapse into one id set in
  `AshPlatform.Security.ActorContext`, so by the time this runs there is no
  hierarchy to walk.

  ## `:global` is bounded by the actor's tenant

  A `:global` grant means every record in the tenant the actor's context was built for
  (`AshPlatform.Security.Types.PrivilegeDepth`), never every record. A call that names a
  tenant is already bounded: a tenant other than the context's is refused
  (`AshPlatform.Security.Checks.ForeignTenant`) and the data layer filters by the one
  named, so the filter is `true`. A call that names none, on a resource tenant-scoped by
  attribute (the base's multitenancy is `global? true`, which accepts it and then adds no
  tenant filter), gets the tenant column equal to the context's `organization_id`: the
  actor's own tenant's rows rather than every tenant's.

  This is the grant's own reach, not a subtraction from the union: every other path still
  adds what it adds. On a resource with no tenant the filter stays `true`, so a host keeps
  privileges on untenanted resources that hold tenants' rows away from tenant roles.

  A column's grant (`field:`, below) at `:global` stays `true`: it decides what is shown
  on rows a row grant has already admitted, and the row grant is what bounds the call to
  the actor's tenant.

  ## A filter check, not a simple check

  Implemented as `Ash.Policy.FilterCheck` so **reads narrow instead of failing**.
  A user listing teams gets the teams they can see, not a 403 — which is both
  better behaviour and better security, since a forbidden error confirms that a
  record exists.

  Ash applies the same filter as a predicate for writes, so one implementation
  covers create, read, update and destroy.

  ## A grant read off another resource

  `{RoleGrant, as: Resource}` answers from the actor's grant on `Resource` rather than
  on the resource the policy belongs to. It is for a resource that is another one's
  rows moved elsewhere, where a separate privilege would be a second grant over the same
  data: an archive of the audit log is the audit log past its retention window, so reading
  it is reading the log. The depth clauses still test the policy's
  own resource's columns.

  ## A grant on one column

  `{RoleGrant, field: :number}` answers from the actor's `:read` grant on the column's own
  privilege, `"<Resource>#number"`, whatever action is running: it is the check the base
  resource writes into a field policy for each of its `secured_fields`
  (`AshPlatform.Resource`). The verb is fixed because a field grant is a grant
  to see the value, and Ash evaluates field policies on the records a create or update
  returns too; a `:write` grant on the column does not exist. The depth clauses test the
  policy's own resource's columns, so a field grant at `:local` reveals the column on the
  rows in that business unit and leaves it hidden on the rest.

  ## Never queries

  Everything comes from the precomputed context: a policy check that issues a
  query is a bug, not a slow path.
  """

  use Ash.Policy.FilterCheck

  alias AshPlatform.Security.AccessRight
  alias AshPlatform.Security.ActorContext

  @impl true
  def describe(opts) do
    cond do
      field = Keyword.get(opts, :field) ->
        "actor holds a role granting read on the #{field} column at sufficient depth"

      resource = Keyword.get(opts, :as) ->
        "actor holds a role granting this action on #{inspect(resource)}"

      true ->
        "actor holds a role granting this action at sufficient depth"
    end
  end

  @doc """
  The privilege key of `field` on `resource`: `"<inspect(resource)>#<field>"`. The
  host's privilege catalogue writes one `:read` privilege under it for each secured
  field.
  """
  @spec field_key(module(), atom()) :: String.t()
  def field_key(resource, field), do: "#{inspect(resource)}##{field}"

  @impl true
  def filter(actor, authorizer, opts) do
    context = ActorContext.of(actor)
    field = Keyword.get(opts, :field)

    granted_on =
      if field,
        do: field_key(authorizer.resource, field),
        else: Keyword.get(opts, :as) || authorizer.resource

    verb = if field, do: :read, else: verb(authorizer)

    cond do
      # A system actor is not subject to grants, but it reaches no further here
      # than through its own bypass: not a `human_only` action, and a
      # `machinery_only` one only as the machinery system actor. Without this the union
      # would hand back what the narrowed bypass withheld.
      context.system? ->
        AshPlatform.Security.ActionReach.system_actor?(
          actor,
          authorizer.resource,
          authorizer.action
        )

      is_nil(context.user_id) ->
        false

      generic?(authorizer) ->
        ActorContext.grant(context, granted_on, verb).global?

      true ->
        grant = ActorContext.grant(context, granted_on, verb)
        build_filter(grant, context, authorizer, field)
    end
  end

  # A generic action has no row for a depth to reach, and Ash refuses to
  # evaluate a filter for one (it raises rather than forbidding). So only a
  # grant that reaches every row -- `:global` -- authorizes it; a narrower one
  # contributes `false`. This is the answer the raise already enforced, made
  # a clean refusal that `Ash.can?/3` (the ACP palette's pruning) can report.
  defp generic?(%{action: %{type: :action}}), do: true
  defp generic?(_authorizer), do: false

  defp verb(authorizer) do
    AccessRight.for_action_type(authorizer.action.type)
  end

  defp build_filter(grant, context, %{resource: resource} = authorizer, field) do
    cond do
      # A column's grant decides what is shown on rows a row grant has already admitted,
      # and the row grant is what bounds a call to the actor's tenant. At `:global` the
      # column is shown on every one of them.
      grant.global? and not is_nil(field) ->
        true

      grant.global? ->
        tenant_clause(context, authorizer)

      true ->
        [business_unit_clause(grant, resource), basic_clause(grant, context, resource)]
        |> Enum.reject(&is_nil/1)
        |> combine()
    end
  end

  # Depth :global -- every record in the context's tenant.
  #
  # A call that names a tenant needs no clause: `ForeignTenant` has refused any tenant
  # but the context's, and the data layer filters by the one named. So it stays `true`,
  # and a caller asking whether a read is authorized outright (`Ash.can/3`) is answered
  # as before. A create needs none either: its row's tenant column is the call's tenant
  # (it is not writable), and a filter would only force Ash to authorize the create
  # after the insert. A resource that is not tenant-scoped by attribute has no column to
  # say whose a row is, and is reached whole.
  #
  # What is left is a read, update or destroy of a tenant-scoped resource with no tenant,
  # which `global? true` accepts with no tenant filter: the clause bounds it to the
  # context's tenant. A context with no tenant holds no grants, so the `nil` clause is a
  # fail-closed guard.
  defp tenant_clause(context, authorizer) do
    if tenantless_call_on_tenant_scoped?(authorizer) do
      attribute = Ash.Resource.Info.multitenancy_attribute(authorizer.resource)

      case context.organization_id do
        nil -> false
        organization_id -> expr(^Ash.Expr.ref(attribute) == ^organization_id)
      end
    else
      true
    end
  end

  defp tenantless_call_on_tenant_scoped?(%{action: %{type: :create}}), do: false

  defp tenantless_call_on_tenant_scoped?(%{resource: resource} = authorizer) do
    Ash.Resource.Info.multitenancy_strategy(resource) == :attribute and
      is_nil(call_tenant(authorizer))
  end

  defp call_tenant(%{subject: %{to_tenant: tenant}}) when not is_nil(tenant), do: tenant
  defp call_tenant(%{subject: %{tenant: tenant}}), do: tenant
  defp call_tenant(_authorizer), do: nil

  # Depth :local / :deep -- the record's owning business unit is in reach.
  defp business_unit_clause(grant, resource) do
    ids = MapSet.to_list(grant.business_unit_ids)

    cond do
      ids == [] -> nil
      not has_attribute?(resource, :owning_business_unit_id) -> nil
      true -> expr(owning_business_unit_id in ^ids)
    end
  end

  # Depth :basic -- I own it, or one of my teams does.
  #
  # Only meaningful for :user_owned resources. A :business_owned resource has no
  # owner_id at all, which is exactly why Privilege refuses to grant :basic on
  # one (see Privilege.legal_depths/1).
  defp basic_clause(grant, context, resource) do
    cond do
      not grant.basic? ->
        nil

      not has_attribute?(resource, :owner_id) ->
        nil

      context.team_ids == [] ->
        expr(owner_id == ^context.user_id)

      true ->
        principal_ids = [context.user_id | context.team_ids]
        expr(owner_id in ^principal_ids)
    end
  end

  defp combine([]), do: false
  defp combine([clause]), do: clause
  defp combine([a, b]), do: expr(^a or ^b)

  defp has_attribute?(resource, name) do
    not is_nil(Ash.Resource.Info.attribute(resource, name))
  end

  require Ash.Expr
  import Ash.Expr, only: [expr: 1]
end
