defmodule AshPlatform.Security.LiveRowsTest do
  @moduledoc """
  The actor context reads live roles, teams and assignments only, and looking costs no query
  of its own. The host here hides no deleted row, so the package is what leaves them out.
  """

  # `async: false` for the repo: `AshPlatform.LibraryCase` starts it under its one name.
  use AshPlatform.LibraryCase, async: false

  alias AshPlatform.Security.ActorContext.Grant
  alias AshPlatform.Test.LiveRows
  alias AshPlatform.Test.LiveRows.ActorContext

  @thing "Thing"

  setup do
    org = Ash.UUID.generate()
    path = "/#{org}/"
    Process.put(:org, org)
    unit = create(LiveRows.BusinessUnit, path: path)
    child = create(LiveRows.BusinessUnit, path: path <> "child/")

    user = create(LiveRows.User, owning_business_unit_id: unit.id)
    role = create(LiveRows.Role, name: "Direct")
    team_role_role = create(LiveRows.Role, name: "Through the team")
    team = create(LiveRows.Team, name: "Team")

    %{
      org: org,
      unit: unit,
      child: child,
      user: user,
      role: role,
      team: team,
      team_held: team_role_role,
      # read at :global, append at :local, write at :deep, all by the direct role
      privilege: grant(role, :read, :global),
      local: grant(role, :append, :local),
      deep: grant(role, :write, :deep),
      basic: grant(role, :append_to, :basic),
      team_privilege: grant(team_role_role, :delete, :global),
      user_role:
        create(LiveRows.UserRole,
          user_id: user.id,
          role_id: role.id,
          scoping_business_unit_id: unit.id
        ),
      membership: create(LiveRows.Membership, user_id: user.id, team_id: team.id),
      team_role:
        create(LiveRows.TeamRole,
          team_id: team.id,
          role_id: team_role_role.id,
          scoping_business_unit_id: unit.id
        ),
      automation_role:
        create(LiveRows.AutomationRole,
          principal: :helper,
          role_id: role.id,
          scoping_business_unit_id: unit.id
        ),
      share: share(user.id),
      team_share: share(team.id)
    }
  end

  defp create(resource, attrs),
    do: Ash.create!(resource, Map.new(attrs), tenant: Process.get(:org), authorize?: false)

  defp set(row, attrs), do: Ash.update!(row, Map.new(attrs), action: :set, authorize?: false)
  defp delete(row), do: set(row, archived_at: DateTime.utc_now())
  defp restore(row), do: set(row, archived_at: nil)

  defp grant(role, verb, depth) do
    privilege =
      Ash.create!(AshPlatform.Test.Privilege, %{resource_name: @thing, access_right: verb},
        authorize?: false
      )

    create(LiveRows.RolePrivilege, role_id: role.id, privilege_id: privilege.id, depth: depth)
  end

  defp share(principal_id) do
    create(LiveRows.AccessGrant,
      principal_id: principal_id,
      resource_name: @thing,
      record_id: Ash.UUID.generate(),
      rights_mask: AshPlatform.Security.AccessRight.to_mask([:read])
    )
  end

  defp build(c, opts \\ []), do: ActorContext.build(c.user, Keyword.put(opts, :tenant, c.org))
  defp helper(c), do: ActorContext.build_automation(:helper, c.org)

  defp verbs(context), do: context.grants |> Map.keys() |> Enum.map(&elem(&1, 1)) |> Enum.sort()
  defp units(context, verb), do: ActorContext.grant(context, @thing, verb).business_unit_ids
  defp shared(context), do: ActorContext.shared_record_ids(context, @thing, :read) |> Enum.sort()

  @direct [:append, :append_to, :read, :write]

  test "everything live counts", c do
    context = build(c)
    assert verbs(context) == Enum.sort([:delete | @direct])
    assert context.team_ids == [c.team.id]
    assert units(context, :append) == MapSet.new([c.unit.id])
    assert units(context, :write) == MapSet.new([c.unit.id, c.child.id])
    assert shared(context) == Enum.sort([c.share.record_id, c.team_share.record_id])
    assert verbs(helper(c)) == @direct
  end

  describe "a role" do
    test "held directly counts while it is live, and again once restored", c do
      before = build(c)
      deleted = delete(c.role)
      assert verbs(build(c)) == [:delete]

      restore(deleted)
      assert build(c) == before
    end

    test "held through a team counts while it is live", c do
      deleted = delete(c.team_held)
      assert verbs(build(c)) == @direct
      # The team is still the person's: what it owns and what is shared with it stay.
      assert build(c).team_ids == [c.team.id]

      restore(deleted)
      assert :delete in verbs(build(c))
    end

    test "held by an automation principal counts while it is live", c do
      deleted = delete(c.role)
      assert helper(c).grants == %{}

      restore(deleted)
      assert verbs(helper(c)) == @direct
    end

    test "keeps its holders while deleted, for a review of a change to it", c do
      delete(c.role)

      assert LiveRows.PrivilegedRoles.holder_ids(c.role.id, authorize?: false, tenant: c.org) == [
               c.user.id
             ]
    end
  end

  test "a role, a team and a unit are the tenant's own", c do
    other = Ash.UUID.generate()

    set(c.unit, organization_id: other)
    assert units(build(c), :append) == MapSet.new()

    set(c.team, organization_id: other)
    assert build(c).team_ids == []

    set(c.role, organization_id: other)
    assert build(c).grants == %{}
  end

  test "a role privilege counts while it is live", c do
    delete(c.privilege)
    assert verbs(build(c)) == [:append, :append_to, :delete, :write]
    assert verbs(helper(c)) == [:append, :append_to, :write]
  end

  describe "a team" do
    test "is its members' while it is live, with its roles and shares", c do
      deleted = delete(c.team)
      context = build(c)
      assert {context.team_ids, verbs(context)} == {[], @direct}
      assert shared(context) == [c.share.record_id]

      restore(deleted)
      assert :delete in verbs(build(c))
    end

    test "is a member's while the membership is live", c do
      delete(c.membership)
      context = build(c)
      assert {context.team_ids, verbs(context)} == {[], @direct}
      assert shared(context) == [c.share.record_id]
    end
  end

  describe "an assignment" do
    test "counts while it is live", c do
      delete(c.user_role)
      assert verbs(build(c)) == [:delete]

      delete(c.team_role)
      assert verbs(build(c)) == []

      delete(c.automation_role)
      assert helper(c).grants == %{}
    end

    test "counts until the instant it ends", c do
      ends = ~U[2030-01-01 00:00:00.000000Z]
      set(c.user_role, valid_until: ends)
      set(c.team_role, valid_until: ends)

      assert verbs(build(c, now: DateTime.add(ends, -1))) == Enum.sort([:delete | @direct])
      assert verbs(build(c, now: ends)) == []
    end

    test "of an automation principal counts until it ends", c do
      set(c.automation_role, valid_until: DateTime.add(DateTime.utc_now(), 3600))
      assert verbs(helper(c)) == @direct

      set(c.automation_role, valid_until: DateTime.add(DateTime.utc_now(), -1))
      assert helper(c).grants == %{}
    end
  end

  describe "a business unit" do
    test "scopes a grant while it is live; a depth that names no unit stays", c do
      delete(c.unit)

      for context <- [build(c), helper(c)] do
        assert units(context, :append) == MapSet.new()
        assert units(context, :write) == MapSet.new()
        assert %Grant{global?: true} = ActorContext.grant(context, @thing, :read)
        assert %Grant{basic?: true} = ActorContext.grant(context, @thing, :append_to)
      end
    end

    test "is under a deep grant while it is live", c do
      delete(c.child)
      assert units(build(c), :write) == MapSet.new([c.unit.id])
    end

    test "gives a person their tenant while it is live", c do
      person = Map.take(c.user, [:id, :owning_business_unit_id])
      assert ActorContext.build(person).organization_id == c.org

      delete(c.unit)
      assert %{organization_id: nil, grants: none} = ActorContext.build(person)
      assert none == %{}
    end
  end

  test "a share counts while it is live", c do
    delete(c.share)
    assert shared(build(c)) == [c.team_share.record_id]
  end

  describe "a manager's reach" do
    setup c do
      boss = create(LiveRows.User, owning_business_unit_id: c.unit.id)
      set(c.user, manager_id: boss.id)
      %{boss: boss}
    end

    defp below(c), do: LiveRows.ManagerContext.build(c.boss, tenant: c.org).hierarchy

    test "goes through a report's live teams", c do
      assert Enum.sort(below(c).direct_principal_ids) == Enum.sort([c.user.id, c.team.id])

      delete(c.team)
      assert below(c).direct_principal_ids == [c.user.id]
      assert below(c).direct_shared[{@thing, :read}] == MapSet.new([c.share.record_id])
    end

    test "goes through live memberships and reports", c do
      delete(c.membership)
      assert below(c).direct_principal_ids == [c.user.id]

      delete(c.user)
      assert below(c).direct_principal_ids == []
    end

    test "ends with the manager's own unit, and what is under it", c do
      set(c.user, owning_business_unit_id: c.child.id)
      assert c.user.id in below(c).direct_principal_ids

      delete(c.unit)
      assert below(c).direct_principal_ids == []
    end
  end

  test "a system actor's context comes from no role", c do
    for row <- [c.role, c.team_held, c.team, c.unit], do: delete(row)
    assert %{system?: true} = ActorContext.system(c.org)
  end

  test "a tenant that deleted its only role is left with nobody who holds a grant", c do
    delete(c.role)
    delete(c.team_held)
    assert build(c).grants == %{}
  end

  test "the context takes the queries it names, whatever is deleted", c do
    # Memberships, the two assignment sources, role privileges, the two for the deep unit,
    # shares. The privileges themselves are not on Postgres here.
    assert queries(fn -> build(c) end) == 7

    delete(c.unit)
    assert queries(fn -> build(c) end) == 5

    delete(c.role)
    delete(c.team_held)
    assert queries(fn -> build(c) end) == 5
  end

  defp queries(fun) do
    test = self()
    id = make_ref()

    :telemetry.attach(
      id,
      [:ash_platform, :test, :repo, :query],
      fn _event, _measurements, _metadata, _config -> send(test, {id, self()}) end,
      nil
    )

    try do
      fun.()
    after
      :telemetry.detach(id)
    end

    count(id, 0)
  end

  defp count(id, n) do
    receive do
      {^id, _pid} -> count(id, n + 1)
    after
      0 -> n
    end
  end

  describe "a resource the context cannot ask" do
    defmodule NoTeam do
      @moduledoc false
      use AshPlatform.Security.ActorContext,
          Keyword.new(
            LiveRows.ActorContext.__sources__()
            |> Map.put(:team_membership, LiveRows.UserRole)
          )
    end

    defmodule NoRole do
      @moduledoc false
      use AshPlatform.Security.ActorContext,
          Keyword.new(
            LiveRows.ActorContext.__sources__()
            |> Map.put(:role_privilege, LiveRows.UserRole)
          )
    end

    test "a membership with no team, a role privilege with no role", c do
      for {context, name} <- [{NoTeam, "team"}, {NoRole, "role"}] do
        assert_raise ArgumentError, ~r/needs a `#{name}` relationship/, fn ->
          context.build(c.user, tenant: c.org)
        end
      end
    end
  end
end
