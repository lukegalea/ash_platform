defmodule AshPlatform.Security.PrivilegeCatalogueTest do
  @moduledoc """
  The privilege catalogue is derived from the resources the host governs: one row per
  verb per resource and one per secured column, each with the depths its ownership model
  can reach, narrowed for an owner-only resource.
  """

  use ExUnit.Case, async: true

  alias AshPlatform.Security.{AccessRight, PrivilegeCatalogue}
  alias AshPlatform.Test.{Diary, Privilege, Setting, Thing, Unit}

  defp rows(resources), do: PrivilegeCatalogue.desired_privileges(Privilege, resources)

  defp depths(row),
    do: for(d <- [:basic, :local, :deep, :global], Map.fetch!(row, :"can_be_#{d}"), do: d)

  test "the resources on the base in the host's domains, plus the ones it governs besides" do
    resources = PrivilegeCatalogue.platform_resources([AshPlatform.Test.Domain], [Setting])

    assert Thing in resources and Unit in resources and Setting in resources
    assert resources == Enum.sort_by(Enum.uniq(resources), &inspect/1)

    # Only the domains named: the authority domain's role is not in the test domain.
    refute AshPlatform.Test.Role in PrivilegeCatalogue.platform_resources([
             AshPlatform.Test.Domain
           ])
  end

  test "one row per verb, named Dataverse style, with the depths its ownership reaches" do
    thing = rows([Thing])

    by_verb =
      thing
      |> Enum.reject(&String.contains?(&1.resource_name, "#"))
      |> Map.new(&{&1.access_right, &1})

    assert Map.keys(by_verb) |> Enum.sort() == Enum.sort(AccessRight.verbs())
    assert by_verb.read.name == "prvReadThing"
    assert depths(by_verb.write) == [:basic, :local, :deep, :global]

    assert [unit_read] = Enum.filter(rows([Unit]), &(&1.access_right == :read))
    assert depths(unit_read) == [:local, :deep, :global]

    assert [setting_read] = Enum.filter(rows([Setting]), &(&1.access_right == :read))
    assert depths(setting_read) == [:global]
  end

  test "a secured column is one more read privilege, keyed and named for the column" do
    assert [column] =
             Enum.filter(rows([Thing]), &(&1.resource_name == "#{inspect(Thing)}#secret"))

    assert column.access_right == :read
    assert column.name == "prvReadThing.secret"
    assert depths(column) == [:basic, :local, :deep, :global]
  end

  test "an owner-only resource is grantable at :basic and no wider" do
    for row <- rows([Diary]), do: assert(depths(row) == [:basic])
    assert PrivilegeCatalogue.legal_depths_for(Privilege, Diary, :user_owned) == [:basic]
  end

  test "the widest depth a privilege allows, and a column's resource" do
    assert PrivilegeCatalogue.widest_depth(%{
             can_be_global: false,
             can_be_deep: true,
             can_be_local: true,
             can_be_basic: true
           }) == :deep

    assert PrivilegeCatalogue.widest_depth(%{
             can_be_global: false,
             can_be_deep: false,
             can_be_local: false,
             can_be_basic: false
           }) == nil

    assert PrivilegeCatalogue.base_resource_name("MyApp.Credential#number") == "MyApp.Credential"
    assert PrivilegeCatalogue.base_resource_name("MyApp.Credential") == "MyApp.Credential"
  end

  test "the ownership model is the resource's own; without one, only :global is legal" do
    assert PrivilegeCatalogue.ownership(Unit) == :business_owned
    assert PrivilegeCatalogue.ownership(AshPlatform.Test.Role) == :none
    assert PrivilegeCatalogue.legal_depths(:none) == [:global]
  end
end
