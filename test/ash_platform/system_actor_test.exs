defmodule AshPlatform.SystemActorTest do
  use ExUnit.Case, async: true

  alias AshPlatform.SystemActor
  alias AshPlatform.Test.SystemActor, as: Actors

  test "the host's declared names are functions returning the package's struct" do
    assert %SystemActor{name: :oban, catalogue: Actors} = Actors.oban()
    assert Enum.map(Actors.all(), & &1.name) == [:oban, :seed, :ai, :system]
    assert Actors.to_string(Actors.seed()) == "seed"
  end

  test "an unprivileged name has no authority, every other one does" do
    refute SystemActor.privileged?(Actors.ai())
    assert SystemActor.privileged?(Actors.seed())
  end

  test "only the catalogue's machinery actor is the machinery actor" do
    assert SystemActor.machinery?(Actors.oban())
    refute SystemActor.machinery?(Actors.seed())
    refute SystemActor.machinery?(%{name: :oban})
  end
end
