defmodule AshPlatform.AttributionTest do
  use ExUnit.Case, async: true

  alias AshPlatform.Attribution

  test "an actor acting for someone carries the operator, and only then" do
    subject = %AshPlatform.Test.Thing{id: Ash.UUID.generate()}
    operator = Ash.UUID.generate()

    refute Attribution.on_behalf?(subject)
    acting = Attribution.acting_as(subject, %{id: operator})
    assert Attribution.operator_id(acting) == operator
    assert Attribution.on_behalf?(acting)
    assert Attribution.acting_as(subject, nil) == subject
  end
end
