defmodule AshPlatform.Security.Validations.OperatorPrivilegeNeedsSystemActor do
  @moduledoc """
  Refuses a role grant of an operator-only privilege
  (`AshPlatform.Security.PrivilegeCatalogue`'s `operator_only?/1`) unless a system actor
  makes it, or trusted server code that has turned authorization off
  (`authorize?: false`: never reachable from a request, an API or a tenant's admin UI, all
  of which act as an authorized person).

  A tenant's administrator typically holds `write` on roles and role grants, so without
  this they could grant themselves a privilege on an untenanted resource, where a
  `:global` grant reaches every tenant's rows. The legitimate path is the host's own
  operator provisioning, run as a system actor.

  On the host's role privilege resource, whose `privilege` relationship leads to the
  privilege catalogue:

      validate {AshPlatform.Security.Validations.OperatorPrivilegeNeedsSystemActor,
                granted_by: "`mix my_app.grant_operator`"}

  `:granted_by` names that path in the error. Without it the error says a system actor.

  The privilege lookup is a query, which is fine here: this is a validation on a write,
  not a policy check.
  """

  use Ash.Resource.Validation

  require Ash.Query

  alias AshPlatform.Security.Checks.SystemActor

  @impl true
  def validate(changeset, opts, context) do
    catalogue = Ash.Resource.Info.relationship(changeset.resource, :privilege).destination

    with privilege_id when not is_nil(privilege_id) <-
           Ash.Changeset.get_attribute(changeset, :privilege_id),
         {:ok, %{resource_name: resource_name, name: name}} <- fetch(catalogue, privilege_id),
         true <- catalogue.operator_only?(resource_name),
         true <- context.authorize? != false,
         false <- SystemActor.match?(context.actor, nil, []) do
      {:error,
       Ash.Error.Changes.InvalidAttribute.exception(
         field: :privilege_id,
         message:
           "#{name} is reserved for the platform operator and can only be granted " <>
             "by #{opts[:granted_by] || "a system actor"}"
       )}
    else
      _ -> :ok
    end
  end

  defp fetch(catalogue, privilege_id) do
    catalogue
    |> Ash.Query.filter(id == ^privilege_id)
    |> Ash.Query.select([:id, :name, :resource_name])
    |> Ash.read_one(authorize?: false)
  end
end
