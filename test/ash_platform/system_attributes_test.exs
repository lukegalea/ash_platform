defmodule AshPlatform.SystemAttributesTest do
  use ExUnit.Case, async: true

  alias AshPlatform.Test.{Setting, Thing, Unit}

  defp attribute(resource, name), do: Ash.Resource.Info.attribute(resource, name)

  test "every stored resource gets the provenance columns and the row version" do
    for resource <- [Thing, Unit, Setting],
        name <- [
          :created_on,
          :modified_on,
          :created_by_id,
          :modified_by_id,
          :created_on_behalf_by_id,
          :modified_on_behalf_by_id,
          :version_number
        ] do
      assert attribute(resource, name), "#{inspect(resource)} lacks #{name}"
    end
  end

  test "a user-owned resource gets an owner, its type and the denormalised owning columns" do
    for name <- [
          :owner_id,
          :owner_type,
          :owning_user_id,
          :owning_team_id,
          :owning_business_unit_id
        ] do
      assert attribute(Thing, name)
    end
  end

  test "a business-owned resource gets only its owning business unit" do
    assert attribute(Unit, :owning_business_unit_id)
    refute attribute(Unit, :owner_id)
  end

  test "an organization-owned resource gets no owner columns" do
    refute attribute(Setting, :owner_id)
    refute attribute(Setting, :owning_business_unit_id)
  end

  test "a tenant-scoped resource carries organization_id under attribute multitenancy" do
    assert attribute(Thing, :organization_id)
    assert Ash.Resource.Info.multitenancy_strategy(Thing) == :attribute
    assert Ash.Resource.Info.multitenancy_attribute(Thing) == :organization_id
    assert Ash.Resource.Info.multitenancy_global?(Thing)
    refute attribute(Setting, :organization_id)
  end

  test "the lifecycle is a status and two derived codes, with one transition action each" do
    assert %{default: default} = attribute(Thing, :lifecycle_status)
    assert default == AshPlatform.Lifecycle.default_status()
    assert Ash.Resource.Info.calculation(Thing, :state_code)
    assert Ash.Resource.Info.calculation(Thing, :status_code)

    for {action, _from, _to} <- AshPlatform.Lifecycle.transitions() do
      assert Ash.Resource.Info.action(Thing, action), "no transition action #{action}"
    end

    refute attribute(Unit, :lifecycle_status)
  end

  test "every update action carries the optimistic lock" do
    assert Enum.any?(
             Ash.Resource.Info.changes(Thing),
             &match?({Ash.Resource.Change.OptimisticLock, _}, &1.change)
           )
  end

  test "the platform section records what the base was given" do
    assert Spark.Dsl.Extension.get_opt(Thing, [:platform], :cdm_entity, nil) == "Thing"
    assert Spark.Dsl.Extension.get_opt(Thing, [:platform], :human_only, []) == [:approve]
    assert Spark.Dsl.Extension.get_opt(Thing, [:platform], :secured_fields, []) == [:secret]
  end
end
