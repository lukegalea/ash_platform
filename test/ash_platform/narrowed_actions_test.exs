defmodule AshPlatform.NarrowedActionsTest do
  @moduledoc """
  The compile-time guards on `human_only:`, `machinery_only:`, `engine_only:` and
  `changes_authority:`: they must name real actions and must not contradict each other
  or `self_service:`. The verifier runs on a real resource's DSL with one option changed.
  """

  use ExUnit.Case, async: true

  alias AshPlatform.Test.Thing
  alias AshPlatform.Verifiers.NarrowedActions
  alias Spark.Dsl.Transformer

  defp thing(changes) do
    Enum.reduce(changes, Thing.spark_dsl_config(), fn {option, value}, dsl ->
      Transformer.set_option(dsl, [:platform], option, value)
    end)
  end

  defp refusal(dsl) do
    assert {:error, %Spark.Error.DslError{message: message}} = NarrowedActions.verify(dsl)
    message
  end

  test "the test resource's declarations are well formed" do
    assert :ok = NarrowedActions.verify(Thing.spark_dsl_config())
  end

  test "a misspelt human_only action is refused" do
    assert refusal(thing(human_only: [:aprove])) =~ "human_only :aprove: no such action"
  end

  test "a misspelt machinery_only action is refused" do
    assert refusal(thing(machinery_only: [:clam])) =~ "machinery_only :clam: no such action"
  end

  test "a misspelt changes_authority action is refused" do
    assert refusal(thing(changes_authority: [:asign])) =~
             "changes_authority :asign: no such action"
  end

  test "an action cannot be both human-only and machinery-only" do
    assert refusal(thing(human_only: [:approve, :claim])) =~
             "machinery_only :claim is both human_only and machinery_only"
  end

  test "a misspelt engine_only action is refused" do
    assert refusal(thing(engine_only: [:creat])) =~ "engine_only :creat: no such action"
  end

  test "an engine-only action cannot also be human-only, machinery-only or self-service" do
    for {action, label} <- [approve: "human_only", claim: "machinery_only", mine: "self_service"] do
      assert refusal(thing(engine_only: [action])) =~
               "engine_only #{inspect(action)} is also #{label}"
    end
  end

  test "a machinery-only action cannot also be self-service" do
    assert refusal(thing(self_service: [:mine, :claim])) =~
             "machinery_only :claim is machinery_only and self_service"
  end
end
