defmodule AshPlatform.Security.GrantsTest do
  @moduledoc """
  The grant union end to end on an ETS host: a context built from role rows, attached
  to the actor, and the base's policies reading it without a query.
  """

  use ExUnit.Case, async: false

  alias AshPlatform.Security.ActorContext
  alias AshPlatform.Test

  alias AshPlatform.Test.{
    AccessGrant,
    AutomationRole,
    BusinessUnit,
    Privilege,
    RolePrivilege,
    TeamMembership,
    TeamRole,
    Thing,
    UserRole
  }

  setup do
    org = Ash.UUID.generate()
    other_org = Ash.UUID.generate()
    bu = Ash.UUID.generate()
    sibling_bu = Ash.UUID.generate()

    for {id, path} <- [{bu, "a."}, {sibling_bu, "b."}] do
      Ash.create!(BusinessUnit, %{id: id, path: path, organization_id: org}, authorize?: false)
    end

    %{org: org, other_org: other_org, bu: bu, sibling_bu: sibling_bu}
  end

  defp person(org_bu, extra \\ %{}) do
    Map.merge(
      %{
        __struct__: Test.Person,
        id: Ash.UUID.generate(),
        owning_business_unit_id: org_bu,
        lifecycle_status: :active
      },
      extra
    )
  end

  defp privilege(resource, verb) do
    Ash.create!(
      Privilege,
      %{resource_name: inspect(resource), access_right: verb, name: "prv#{verb}"},
      authorize?: false
    )
  end

  defp role_with(org, grants) do
    role_id = Ash.UUID.generate()

    for {resource, verb, depth} <- grants do
      Ash.create!(
        RolePrivilege,
        %{role_id: role_id, depth: depth, privilege_id: privilege(resource, verb).id},
        tenant: org,
        authorize?: false
      )
    end

    role_id
  end

  defp assign(org, user, role_id, attrs \\ %{}) do
    Ash.create!(
      UserRole,
      Map.merge(%{user_id: user.id, role_id: role_id}, attrs),
      tenant: org,
      authorize?: false
    )
  end

  defp thing!(org, attrs) do
    Ash.create!(Thing, Map.merge(%{name: "t"}, attrs), tenant: org, authorize?: false)
  end

  defp read_as(actor, org) do
    Thing |> Ash.read!(actor: actor, tenant: org) |> Enum.map(& &1.id) |> MapSet.new()
  end

  # A context with no grant reduces every policy to `false`, so Ash refuses the read
  # outright instead of running it with an empty filter.
  defp refused?(actor, org),
    do: match?({:error, %Ash.Error.Forbidden{}}, Ash.read(Thing, actor: actor, tenant: org))

  defp acting(user), do: ActorContext.attach(user, Test.ActorContext.build(user))

  describe "building a context" do
    test "a person with no roles holds no grants and reads nothing", %{org: org, bu: bu} do
      user = person(bu)
      thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      context = Test.ActorContext.build(user)
      assert context.organization_id == org
      assert context.grants == %{}
      assert refused?(acting(user), org)
    end

    test "the tenant is read through the person's business unit", %{org: org, bu: bu} do
      assert Test.ActorContext.tenant(acting(person(bu))) == org
    end

    test "a person with no tenant gets no grants, and nothing is read for them" do
      context = Test.ActorContext.build(person(nil))
      assert context.organization_id == nil and context.grants == %{}
    end

    test "the host's extend/3 fills its own fields", %{bu: bu} do
      context = Test.ActorContext.build(person(bu, %{badge: :gold}))
      assert context.notes == [:extended] and context.badge == :gold
    end

    test "a role row past its valid_until grants nothing", %{org: org, bu: bu} do
      user = person(bu)
      role = role_with(org, [{Thing, :read, :global}])
      assign(org, user, role, %{valid_until: DateTime.add(DateTime.utc_now(), -60)})

      assert Test.ActorContext.build(user).grants == %{}
    end
  end

  describe "the grant union" do
    test ":global reaches every row of the tenant", %{org: org, bu: bu, sibling_bu: sibling} do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :read, :global}]))
      a = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      b = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: sibling})

      assert read_as(acting(user), org) == MapSet.new([a.id, b.id])
    end

    test ":local reaches the scoping business unit only", %{org: org, bu: bu, sibling_bu: sibling} do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :read, :local}]), %{scoping_business_unit_id: bu})
      a = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      _b = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: sibling})

      assert read_as(acting(user), org) == MapSet.new([a.id])
    end

    test ":basic reaches what the person or one of their teams owns", %{org: org, bu: bu} do
      user = person(bu)
      team = Ash.UUID.generate()

      Ash.create!(TeamMembership, %{user_id: user.id, team_id: team},
        tenant: org,
        authorize?: false
      )

      assign(org, user, role_with(org, [{Thing, :read, :basic}]))
      mine = thing!(org, %{owner_id: user.id, owning_business_unit_id: bu})
      teams = thing!(org, %{owner_id: team, owner_type: :team, owning_business_unit_id: bu})
      _theirs = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      assert read_as(acting(user), org) == MapSet.new([mine.id, teams.id])
    end

    test "a role held through a team counts", %{org: org, bu: bu} do
      user = person(bu)
      team = Ash.UUID.generate()

      Ash.create!(TeamMembership, %{user_id: user.id, team_id: team},
        tenant: org,
        authorize?: false
      )

      Ash.create!(
        TeamRole,
        %{team_id: team, role_id: role_with(org, [{Thing, :read, :global}])},
        tenant: org,
        authorize?: false
      )

      a = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      assert read_as(acting(user), org) == MapSet.new([a.id])
    end

    test "a record shared with the person is reachable without a role", %{org: org, bu: bu} do
      user = person(bu)
      shared = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      _other = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      Ash.create!(
        AccessGrant,
        %{
          principal_id: user.id,
          resource_name: inspect(Thing),
          record_id: shared.id,
          rights_mask: AshPlatform.Security.AccessRight.to_mask([:read])
        },
        tenant: org,
        authorize?: false
      )

      assert read_as(acting(user), org) == MapSet.new([shared.id])
    end
  end

  describe "the tenant boundary" do
    test "a person's authority does not cross into another tenant", %{
      org: org,
      other_org: other,
      bu: bu
    } do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :read, :global}]))
      thing!(other, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      assert {:error, %Ash.Error.Forbidden{}} =
               Ash.read(Thing, actor: acting(user), tenant: other)
    end

    # Platform multitenancy is `global? true`: a tenant-scoped resource can be read with
    # no tenant, and the data layer then adds no tenant filter. A `:global` grant is every
    # record in the context's tenant, so it bounds such a read itself.
    test "a :global grant on a read with no tenant reaches its own tenant's rows only", %{
      org: org,
      other_org: other,
      bu: bu
    } do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :read, :global}]))
      mine = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      _theirs = thing!(other, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      assert read_as(acting(user), nil) == MapSet.new([mine.id])
      assert read_as(acting(user), org) == MapSet.new([mine.id])
    end

    test "a :global read naming the tenant is authorized outright, with no filter added", %{
      org: org,
      bu: bu
    } do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :read, :global}]))
      query = Ash.Query.for_read(Thing, :read, %{}, actor: acting(user), tenant: org)

      assert {:ok, true, %Ash.Query{filter: filter}} =
               Ash.can(query, acting(user),
                 tenant: org,
                 alter_source?: true,
                 run_queries?: false,
                 maybe_is: false
               )

      assert filter == query.filter
    end

    test "a column's :global grant stays true: the row grant bounds the call", %{
      org: org,
      bu: bu
    } do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :read, :global}]))

      Ash.create!(
        RolePrivilege,
        %{
          role_id: role_with(org, []),
          depth: :global,
          privilege_id:
            Ash.create!(
              Privilege,
              %{
                resource_name: AshPlatform.Security.Checks.RoleGrant.field_key(Thing, :secret),
                access_right: :read,
                name: "prvReadThingSecret"
              },
              authorize?: false
            ).id
        },
        tenant: org,
        authorize?: false
      )
      |> then(&assign(org, user, &1.role_id))

      read = %{resource: Thing, action: Ash.Resource.Info.action(Thing, :read)}

      assert AshPlatform.Security.Checks.RoleGrant.filter(acting(user), read, field: :secret) ==
               true
    end

    test "a person with no grant reads nothing with no tenant", %{
      org: org,
      other_org: other,
      bu: bu
    } do
      thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      thing!(other, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      assert refused?(acting(person(bu)), nil)
    end

    test "a :global write with no tenant does not reach another tenant's row", %{
      org: org,
      other_org: other,
      bu: bu
    } do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :write, :global}, {Thing, :read, :global}]))
      theirs = thing!(other, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      refute Ash.can?({theirs, :update}, acting(user))
    end

    test "a system actor still reads every tenant with no tenant", %{
      org: org,
      other_org: other,
      bu: bu
    } do
      a = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      b = thing!(other, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      # ETS keeps other tests' rows, so the ones made here are a subset of the read.
      assert MapSet.subset?(MapSet.new([a.id, b.id]), read_as(Test.SystemActor.seed(), nil))
    end

    test "a :global grant on a resource with no tenant still reaches every row", %{
      org: org,
      bu: bu
    } do
      user = person(bu)
      assign(org, user, role_with(org, [{Test.Setting, :read, :global}]))

      seeded = MapSet.new(for _ <- 1..2, do: Ash.Seed.seed!(Test.Setting, %{}).id)
      read = Test.Setting |> Ash.read!(actor: acting(user)) |> MapSet.new(& &1.id)

      assert MapSet.subset?(seeded, read)
    end
  end

  describe "system actors" do
    test "a privileged system actor bypasses the union", %{org: org, bu: bu} do
      a = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      assert read_as(Test.SystemActor.seed(), org) == MapSet.new([a.id])
    end

    test "an unprivileged one resolves to nothing and reads nothing", %{org: org, bu: bu} do
      thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      assert refused?(Test.SystemActor.ai(), org)
    end

    test "no system actor reaches a human-only action", %{org: org, bu: bu} do
      thing = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      assert {:error, %Ash.Error.Forbidden{}} =
               thing
               |> Ash.Changeset.for_update(:approve, %{}, actor: Test.SystemActor.seed())
               |> Ash.update()
    end

    test "a machinery-only action admits the machinery actor alone", %{org: org, bu: bu} do
      thing = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})

      assert {:error, %Ash.Error.Forbidden{}} =
               thing
               |> Ash.Changeset.for_update(:claim, %{}, actor: Test.SystemActor.seed())
               |> Ash.update()

      assert {:ok, _} =
               thing
               |> Ash.Changeset.for_update(:claim, %{}, actor: Test.SystemActor.oban())
               |> Ash.update()
    end
  end

  describe "automation principals" do
    test "acting for a person, a principal reaches only what both allow",
         %{org: org, bu: bu, sibling_bu: sibling} do
      user = person(bu, %{badge: :silver})
      assign(org, user, role_with(org, [{Thing, :read, :global}]))

      Ash.create!(
        AutomationRole,
        %{
          principal: :helper,
          role_id: role_with(org, [{Thing, :read, :local}]),
          scoping_business_unit_id: bu
        },
        tenant: org,
        authorize?: false
      )

      principal = Test.ActorContext.build_automation(:helper, org)
      both = Test.ActorContext.intersect(Test.ActorContext.build(user), principal)

      assert both.automation == :helper
      assert both.badge == :silver
      assert both.notes == []

      a = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      _b = thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: sibling})

      actor = %Test.AutomationPrincipal{
        name: :helper,
        id: user.id,
        __ash_platform_context__: both
      }

      assert read_as(actor, org) == MapSet.new([a.id])
    end

    test "a principal never reaches an action that changes authority", %{org: org, bu: bu} do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :write, :global}, {Thing, :read, :global}]))

      Ash.create!(
        AutomationRole,
        %{
          principal: :helper,
          role_id: role_with(org, [{Thing, :write, :global}, {Thing, :read, :global}])
        },
        tenant: org,
        authorize?: false
      )

      both =
        Test.ActorContext.intersect(
          Test.ActorContext.build(user),
          Test.ActorContext.build_automation(:helper, org)
        )

      actor = %Test.AutomationPrincipal{
        name: :helper,
        id: user.id,
        __ash_platform_context__: both
      }

      thing = thing!(org, %{owner_id: user.id, owning_business_unit_id: bu})

      assert {:error, %Ash.Error.Forbidden{}} =
               thing
               |> Ash.Changeset.for_update(:hand_over, %{owner_id: Ash.UUID.generate()},
                 actor: actor
               )
               |> Ash.update()

      assert {:ok, _} =
               thing
               |> Ash.Changeset.for_update(:hand_over, %{owner_id: Ash.UUID.generate()},
                 actor: acting(user)
               )
               |> Ash.update()
    end

    test "a principal carrying a person's whole context still never reaches a human-only action",
         %{org: org, bu: bu} do
      user = person(bu)
      assign(org, user, role_with(org, [{Thing, :write, :global}, {Thing, :read, :global}]))
      thing = thing!(org, %{owner_id: user.id, owning_business_unit_id: bu})

      # The person's own context, attached as is: it names no automation principal, and
      # the struct alone says this actor is one.
      actor = %Test.AutomationPrincipal{
        name: :helper,
        id: user.id,
        __ash_platform_context__: Test.ActorContext.build(user)
      }

      assert ActorContext.automation?(actor)

      assert {:error, %Ash.Error.Forbidden{}} =
               thing
               |> Ash.Changeset.for_update(:approve, %{}, actor: actor)
               |> Ash.update()

      assert {:ok, _} =
               thing
               |> Ash.Changeset.for_update(:approve, %{}, actor: acting(user))
               |> Ash.update()
    end

    test "a principal with no context of its own has no authority", %{org: org, bu: bu} do
      thing!(org, %{owner_id: Ash.UUID.generate(), owning_business_unit_id: bu})
      assert refused?(%Test.AutomationPrincipal{name: :helper}, org)
    end
  end
end
