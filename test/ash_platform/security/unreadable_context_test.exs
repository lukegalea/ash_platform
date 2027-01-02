defmodule AshPlatform.Security.UnreadableContextTest do
  @moduledoc """
  A context one of whose reads fails is not built. Built without that source, it would be the
  context of somebody who holds less, and nobody reading it could tell.
  """

  use ExUnit.Case, async: false

  alias AshPlatform.Security.ActorContext.Unavailable
  alias AshPlatform.Test

  @sources [
    business_unit: Test.BusinessUnit,
    team_membership: Test.TeamMembership,
    user_role: Test.UserRole,
    team_role: Test.TeamRole,
    role_privilege: Test.RolePrivilege,
    access_grant: Test.AccessGrant,
    automation_role: Test.AutomationRole
  ]

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      allow_unregistered? true
    end
  end

  # Each source's stand-in: it has the fields the context's queries name, and its read fails.
  # A context of its own names one of them, and the test host's resources for the rest.
  for {name, resource} <- @sources do
    broken = Module.concat([__MODULE__, Broken, Macro.camelize("#{name}")])
    sources = Keyword.put(@sources, name, broken)

    fields =
      for %{name: field, type: type} <- Ash.Resource.Info.attributes(resource),
          field != :id,
          do: {field, type}

    defmodule broken do
      @moduledoc false
      use Ash.Resource,
        domain: Domain,
        data_layer: Ash.DataLayer.Ets,
        primary_read_warning?: false

      attributes do
        uuid_primary_key :id

        for {field, type} <- fields do
          attribute field, type
        end
      end

      relationships do
        if List.keymember?(fields, :privilege_id, 0) do
          belongs_to :privilege, Test.Privilege, define_attribute?: false
          belongs_to :role, Test.Role, define_attribute?: false
        end

        if List.keymember?(fields, :team_id, 0) do
          belongs_to :team, Test.Squad, define_attribute?: false
        end
      end

      actions do
        read :read do
          primary? true
          prepare fn query, _context -> Ash.Query.add_error(query, "the database is away") end
        end
      end
    end

    defmodule Module.concat([__MODULE__, Context, Macro.camelize("#{name}")]) do
      @moduledoc false
      use AshPlatform.Security.ActorContext, sources
    end
  end

  defp broken(name), do: Module.concat([__MODULE__, Broken, Macro.camelize("#{name}")])
  defp context(name), do: Module.concat([__MODULE__, Context, Macro.camelize("#{name}")])

  setup do
    org = Ash.UUID.generate()
    opts = [tenant: org, authorize?: false]

    unit =
      Ash.create!(Test.BusinessUnit, %{name: "Root", path: "/r/", organization_id: org}, opts)

    user = %{id: Ash.UUID.generate(), owning_business_unit_id: unit.id}
    role = Ash.UUID.generate()
    team = Ash.UUID.generate()

    # A team and a role, so that every source is asked.
    Ash.create!(Test.TeamMembership, %{user_id: user.id, team_id: team}, opts)
    Ash.create!(Test.UserRole, %{user_id: user.id, role_id: role}, opts)
    Ash.create!(Test.AutomationRole, %{principal: :helper, role_id: role}, opts)
    %{org: org, user: user}
  end

  for name <- [
        :business_unit,
        :team_membership,
        :user_role,
        :team_role,
        :role_privilege,
        :access_grant
      ] do
    test "#{name}: the person's context is refused, and says what could not be read", %{
      user: user
    } do
      error = assert_raise Unavailable, fn -> context(unquote(name)).build(user) end

      assert error.resource == broken(unquote(name))
      assert error.plug_status == 503
      assert Exception.message(error) =~ "the database is away"
    end
  end

  test "an automation principal's context is refused too", %{org: org} do
    assert_raise Unavailable, fn -> context(:automation_role).build_automation(:helper, org) end
    assert_raise Unavailable, fn -> context(:role_privilege).build_automation(:helper, org) end
  end

  test "a person with nothing is not a person who could not be read", %{org: org} do
    nobody = %{id: Ash.UUID.generate(), organization_id: org}
    assert %{grants: grants, team_ids: [], shared: shared} = Test.ActorContext.build(nobody)
    assert {grants, shared} == {%{}, %{}}

    # A unit that is not there is an answer, not a failure.
    assert Test.ActorContext.build(%{
             id: nobody.id,
             owning_business_unit_id: Ash.UUID.generate()
           }).organization_id == nil
  end
end
