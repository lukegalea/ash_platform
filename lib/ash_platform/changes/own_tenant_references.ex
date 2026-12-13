defmodule AshPlatform.Changes.OwnTenantReferences do
  @moduledoc """
  A person refers only to rows of their own tenant.

  Added to every resource's creates and updates when the base names a
  `AshPlatform.Security.TenantReferences` module (`use AshPlatform.Resource,
  tenant_references: MyApp.TenantReferences`). For each reference the write sets or changes,
  the row it names must be the tenant's:

    * the tenant is the write's own, or on a resource that is not tenant-scoped the actor's;
    * a tenant-scoped row is the tenant's when it is found in it, and any other when the
      host's `tenant_filter/2` says so;
    * a row nothing ties to a tenant is everyone's to refer to, and nobody's to share.

  ## What a refusal says

  "does not exist", on the column: the same error whether the id is another tenant's or
  nobody's, in the words a foreign key answers the second with. An archived row is not found,
  so it is refused too.

  An action's own validation that looks at the row it names runs earlier, and would answer for
  another tenant's row in its own words. It asks `refers_within_tenant?/3` first and leaves a
  row that is not the tenant's to this.

  ## Who is checked

  A person, and an automation principal, whatever `authorize?` says. A system actor with
  authority and a write with no actor are the host's own machinery and cross tenants by design,
  as they do at the tenant boundary (`AshPlatform.Security.Checks.ForeignTenant`).

  ## When it runs

  Before the action and after authorization, so a caller who may not write learns nothing. It
  is not a policy check: it reads, one query for each reference that changed. The actor's own
  id, unit and teams are on their context and cost none. An atomic update has no hook to wait
  for, so it is checked as the statement is built.
  """

  use Ash.Resource.Change

  alias Ash.Error.Changes.InvalidAttribute
  alias Ash.Resource.Info
  alias AshPlatform.Security.ActorContext
  alias AshPlatform.SystemActor

  require Ash.Query

  @impl true
  def change(changeset, opts, context) do
    if checked?(context.actor),
      do: Ash.Changeset.before_action(changeset, &check(&1, context.actor, opts[:host])),
      else: changeset
  end

  @impl true
  def atomic(changeset, opts, context) do
    if checked?(context.actor),
      do: {:ok, check(changeset, context.actor, opts[:host])},
      else: {:ok, changeset}
  end

  # A reference is checked when it is made, against the rows as they are now.
  @impl true
  def temporal_safe?(_opts), do: true

  @doc """
  Whether what `column` is being set to is a row `actor` may refer to: what the write will be
  held to. True of an unset column, of an actor who is not checked, and of a resource whose
  base keeps no references.
  """
  @spec refers_within_tenant?(Ash.Changeset.t(), atom(), term()) :: boolean()
  def refers_within_tenant?(changeset, column, actor) do
    host = host(changeset.resource)
    reference = host && Enum.find(changed(changeset, host), &match?({^column, _, _}, &1))

    is_nil(reference) or not checked?(actor) or
      allowed(changeset, reference, tenant(changeset, actor), actor, host) == {:ok, true}
  end

  defp host(resource) do
    Enum.find_value(Info.changes(resource), fn
      %{change: {__MODULE__, opts}} -> opts[:host]
      _other -> nil
    end)
  end

  defp checked?(nil), do: false
  defp checked?(%SystemActor{} = actor), do: not SystemActor.privileged?(actor)

  defp checked?(actor),
    do: not (ActorContext.context?(actor) and actor.system?)

  defp check(changeset, actor, host) do
    case changed(changeset, host) do
      [] -> changeset
      changed -> check(changeset, changed, tenant(changeset, actor), actor, host)
    end
  end

  defp check(changeset, changed, tenant, actor, host) do
    Enum.reduce(changed, changeset, fn {column, _target, _id} = reference, changeset ->
      case allowed(changeset, reference, tenant, actor, host) do
        {:ok, true} ->
          changeset

        {:ok, false} ->
          error = InvalidAttribute.exception(field: column, message: "does not exist")
          Ash.Changeset.add_error(changeset, error)

        {:error, error} ->
          Ash.Changeset.add_error(changeset, error)
      end
    end)
  end

  defp changed(changeset, host) do
    for {column, target} <- host.references(changeset.resource),
        id = written(changeset, column),
        is_binary(id),
        changeset.action_type == :create or id != Map.get(changeset.data, column),
        do: {column, target, id}
  end

  # An atomic update may hold a plain value as an atomic; an expression is the action's own,
  # never a caller's input.
  defp written(changeset, column) do
    case Map.fetch(changeset.attributes, column) do
      {:ok, id} -> id
      :error -> Keyword.get(changeset.atomics, column)
    end
  end

  # A resource that is not tenant-scoped has no tenant of its own, and one named on the call is
  # the caller's word.
  defp tenant(changeset, actor) do
    scoped = if Info.multitenancy_strategy(changeset.resource), do: scoped_tenant(changeset)
    scoped || ActorContext.of(actor).organization_id
  end

  defp scoped_tenant(%{to_tenant: tenant}) when not is_nil(tenant), do: tenant
  defp scoped_tenant(%{data: %{organization_id: tenant}}) when is_binary(tenant), do: tenant
  defp scoped_tenant(_changeset), do: nil

  defp allowed(changeset, {column, target, id}, tenant, actor, host) do
    target = resolve(target, changeset, host)

    cond do
      host.any_tenant?(changeset, column, actor) -> exists?(target, id, [])
      is_nil(tenant) -> {:ok, false}
      target == :tenant -> {:ok, to_string(id) == to_string(tenant)}
      own?(column, target, id, tenant, actor, host) -> {:ok, true}
      true -> in_tenants?(target, id, tenant, host)
    end
  end

  defp resolve({:principal, type}, changeset, host) do
    principals = host.__principals__()

    if Ash.Changeset.get_attribute(changeset, type) == :team,
      do: principals.team,
      else: principals.user
  end

  defp resolve({:named_by, column}, changeset, _host),
    do: {:record_of, named_resource(Ash.Changeset.get_attribute(changeset, column))}

  defp resolve(target, _changeset, _host), do: target

  defp named_resource(name) do
    module = Module.safe_concat([name])
    if Code.ensure_loaded?(module) and Info.resource?(module), do: module
  rescue
    ArgumentError -> nil
  end

  # What the actor's context already answers: themselves, their unit and their teams.
  defp own?(column, target, id, tenant, actor, host) do
    case ActorContext.attached(actor) do
      %{organization_id: ^tenant} = own ->
        principals = host.__principals__()

        cond do
          column == :owning_business_unit_id -> id == own.business_unit_id
          is_nil(target) -> false
          target == principals.user -> id == own.user_id
          target == principals.team -> id in own.team_ids
          true -> false
        end

      _none ->
        false
    end
  end

  # A share reaches whoever it names, so a row nothing ties to a tenant is nobody's to share.
  defp in_tenants?({:record_of, nil}, _id, _tenant, _host), do: {:ok, false}

  defp in_tenants?({:record_of, resource}, id, tenant, host),
    do: in_tenant?(resource, id, tenant, host, false)

  defp in_tenants?(resource, id, tenant, host) do
    Enum.reduce_while([tenant | host.shared_tenants(resource)], {:ok, false}, fn tenant, _none ->
      case in_tenant?(resource, id, tenant, host, true) do
        {:ok, false} -> {:cont, {:ok, false}}
        answer -> {:halt, answer}
      end
    end)
  end

  defp in_tenant?(resource, id, tenant, host, untied) do
    if Info.multitenancy_strategy(resource) do
      exists?(resource, id, tenant: tenant)
    else
      case host.tenant_filter(resource, tenant) do
        nil -> {:ok, untied}
        theirs -> exists?(Ash.Query.filter(resource, ^theirs), id, [])
      end
    end
  end

  defp exists?(query, id, opts) do
    query = Ash.Query.new(query)

    case Info.primary_key(query.resource) do
      [key] ->
        query
        |> Ash.Query.filter_input(%{key => id})
        |> Ash.exists([authorize?: false] ++ opts)

      _composite ->
        {:ok, false}
    end
  end
end
