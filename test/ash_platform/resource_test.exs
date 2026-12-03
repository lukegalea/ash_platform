defmodule AshPlatform.ResourceTest do
  use ExUnit.Case, async: true

  test "a facade sets its own opt-outs and refuses one restated beside it" do
    assert_raise ArgumentError, ~r/facade\?: true/, fn ->
      AshPlatform.Resource.__resource__([], [domain: Foo, facade?: true, audit?: false], __ENV__)
    end
  end

  test "an audited resource on a base with no event log is refused" do
    assert_raise ArgumentError, ~r/event_log/, fn ->
      AshPlatform.Resource.__resource__([], [domain: Foo], __ENV__)
    end
  end

  test "every resource carries SystemAttributes, and the state machine with a lifecycle" do
    assert AshPlatform.SystemAttributes in Spark.extensions(AshPlatform.Test.Thing)
    assert AshStateMachine in Spark.extensions(AshPlatform.Test.Thing)
    refute AshStateMachine in Spark.extensions(AshPlatform.Test.Unit)
  end

  test "every platform resource carries the tenant boundary ahead of the grant union" do
    [first | _] = Ash.Policy.Info.policies(AshPlatform.Test.Thing)
    assert {AshPlatform.Security.Checks.ForeignTenant, _} = first.condition |> List.first()
  end

  test "the host's engines each get a narrowed bypass" do
    bypasses =
      AshPlatform.Test.Thing
      |> Ash.Policy.Info.policies()
      |> Enum.filter(& &1.bypass?)
      |> Enum.flat_map(& &1.condition)
      |> Enum.map(&elem(&1, 0))

    assert AshPlatform.Test.EngineCheck in bypasses
    assert AshPlatform.Security.Checks.SystemActor in bypasses
  end
end
