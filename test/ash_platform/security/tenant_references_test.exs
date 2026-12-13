defmodule AshPlatform.Security.TenantReferencesTest do
  @moduledoc "A person's writes name only rows of their own tenant."

  use ExUnit.Case, async: false

  alias AshPlatform.Changes.OwnTenantReferences
  alias AshPlatform.Security.{ActorContext, TenantReferences}
  alias AshPlatform.Test

  alias AshPlatform.Test.{BusinessUnit, Member, Pointer, Privilege, Referrer, Squad}

  setup do
    [ours, theirs] = for _ <- 1..2, do: tenant()
    person = %Test.Person{id: ours.member, owning_business_unit_id: ours.unit}
    %{ours: ours, theirs: theirs, actor: attach(person)}
  end

  defp tenant do
    org = Ash.UUID.generate()
    unit = Ash.UUID.generate()
    Ash.create!(BusinessUnit, %{id: unit, path: "a.", organization_id: org}, authorize?: false)

    %{
      org: org,
      unit: unit,
      squad: Ash.create!(Squad, %{}, tenant: org, authorize?: false).id,
      member: Ash.create!(Member, %{home: org}, authorize?: false).id
    }
  end

  defp attach(person), do: ActorContext.attach(person, Test.ActorContext.build(person))

  defp refer(params, actor, tenant, opts \\ []) do
    params = Map.put_new(params, :owner_id, tenant.member)
    Ash.create(Referrer, params, [actor: actor, tenant: tenant.org] ++ opts)
  end

  defp refusal({:ok, _record}), do: :accepted
  defp refusal({:error, %{errors: errors}}), do: Enum.map(errors, &{&1.field, &1.message})

  test "the references are read from the resource" do
    assert %{
             squad_id: Squad,
             privilege_id: Privilege,
             document_id: Squad,
             record_id: {:named_by, :resource_name},
             owner_id: {:principal, :owner_type},
             owning_business_unit_id: BusinessUnit
           } = Test.TenantReferences.references(Referrer)

    assert Test.TenantReferences.references(Pointer) == %{organization_id: :tenant}
    assert TenantReferences.references(Pointer, []) == %{organization_id: :tenant}
  end

  test "another tenant's row is refused as an id that is nobody's is", ctx do
    %{ours: ours, theirs: theirs, actor: actor} = ctx

    for {column, others, also} <- [
          {:squad_id, & &1.squad, %{}},
          {:document_id, & &1.squad, %{}},
          {:record_id, & &1.squad, %{resource_name: inspect(Squad)}},
          {:record_id, & &1.member, %{resource_name: inspect(Member)}},
          {:owner_id, & &1.member, %{owner_type: :user}},
          {:owner_id, & &1.squad, %{owner_type: :team}},
          {:owning_business_unit_id, & &1.unit, %{}},
          {:owning_user_id, & &1.member, %{}},
          {:owning_team_id, & &1.squad, %{}}
        ] do
      write = fn id -> also |> Map.put(column, id) |> refer(actor, ours) |> refusal() end

      assert write.(others.(theirs)) == [{column, "does not exist"}]
      assert write.(others.(theirs)) == write.(Ash.UUID.generate())
      assert write.(others.(ours)) == :accepted
    end
  end

  test "an update, a bulk write and a write that skips authorization are held to it", ctx do
    %{ours: ours, theirs: theirs, actor: actor} = ctx
    {:ok, row} = refer(%{squad_id: ours.squad}, actor, ours)

    update = fn params -> Ash.update(row, params, actor: actor, tenant: ours.org) end
    assert [{:squad_id, _}] = refusal(update.(%{squad_id: theirs.squad}))
    assert {:ok, _} = update.(%{squad_id: nil})

    assert [{:squad_id, _}] =
             refusal(refer(%{squad_id: theirs.squad}, actor, ours, authorize?: false))

    assert %{status: :error} =
             Referrer
             |> Ash.Query.set_tenant(ours.org)
             |> Ash.bulk_update(:update, %{squad_id: theirs.squad},
               actor: actor,
               strategy: [:atomic, :atomic_batches, :stream],
               return_errors?: true
             )
  end

  test "a row that is not tenant-scoped names only the actor's own tenant", ctx do
    write = &refusal(Ash.create(Pointer, %{organization_id: &1}, actor: ctx.actor))

    assert write.(ctx.ours.org) == :accepted
    assert write.(ctx.theirs.org) == [{:organization_id, "does not exist"}]
  end

  test "a row nothing ties to a tenant is everyone's to refer to, and nobody's to share", ctx do
    shared = Ash.create!(Privilege, %{resource_name: "Shared"}, authorize?: false)

    assert refusal(refer(%{privilege_id: shared.id}, ctx.actor, ctx.ours)) == :accepted

    for name <- [inspect(Privilege), "Nothing.Of.The.Kind"] do
      assert %{record_id: shared.id, resource_name: name}
             |> refer(ctx.actor, ctx.ours)
             |> refusal() == [{:record_id, "does not exist"}]
    end
  end

  test "the host says which tenants are shared, and who may name any", ctx do
    Process.put(:ash_platform_baseline, ctx.theirs.org)
    assert refusal(refer(%{squad_id: ctx.theirs.squad}, ctx.actor, ctx.ours)) == :accepted
    Process.delete(:ash_platform_baseline)

    operator = %{ctx.actor | badge: :operator}
    assert refusal(refer(%{squad_id: ctx.theirs.squad}, operator, ctx.ours)) == :accepted
    assert [_] = refusal(refer(%{squad_id: Ash.UUID.generate()}, operator, ctx.ours))
    assert [_] = refusal(refer(%{document_id: ctx.theirs.squad}, operator, ctx.ours))
  end

  test "the host's machinery crosses tenants, an unprivileged name does not", ctx do
    write = &refusal(refer(%{squad_id: ctx.theirs.squad}, &1, ctx.ours))

    assert write.(nil) == :accepted
    assert write.(Test.SystemActor.oban()) == :accepted
    assert write.(Test.SystemActor.ai()) == [{:squad_id, "does not exist"}]
  end

  test "a validation can ask before it looks at the row", ctx do
    changeset = fn squad ->
      Ash.Changeset.for_create(Referrer, :create, %{squad_id: squad}, tenant: ctx.ours.org)
    end

    within? = &OwnTenantReferences.refers_within_tenant?(changeset.(&1), &2, ctx.actor)

    assert within?.(ctx.ours.squad, :squad_id)
    refute within?.(ctx.theirs.squad, :squad_id)
    assert within?.(ctx.theirs.squad, :document_id)
  end

  test "a base that names no references is unchanged" do
    refute Enum.any?(
             Ash.Resource.Info.changes(Test.Thing),
             &match?(%{change: {OwnTenantReferences, _}}, &1)
           )
  end
end
