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

  test "a system actor no catalogue declares has no authority: it fails closed" do
    refute SystemActor.privileged?(%SystemActor{name: :ai})
    refute SystemActor.privileged?(%SystemActor{name: :seed, catalogue: nil})
    refute SystemActor.privileged?(%SystemActor{name: :seed, catalogue: Enum})
    refute SystemActor.privileged?(%SystemActor{name: :forged, catalogue: Actors})
    refute SystemActor.privileged?(%{name: :seed, catalogue: Actors})
    refute SystemActor.machinery?(%SystemActor{name: :oban})
    refute SystemActor.machinery?(%SystemActor{name: :forged, catalogue: Actors})
  end

  test "a hand-built system actor takes no bypass and gets an empty context" do
    for actor <- [%SystemActor{name: :ai}, %SystemActor{name: :seed}] do
      refute AshPlatform.Security.Checks.SystemActor.match?(actor, nil, [])
      context = AshPlatform.Test.ActorContext.for_actor(actor, [])
      refute context.system?
      assert context.grants == %{}
    end

    assert AshPlatform.Test.ActorContext.for_actor(Actors.seed(), []).system?
  end

  test "only the catalogue's machinery actor is the machinery actor" do
    assert SystemActor.machinery?(Actors.oban())
    refute SystemActor.machinery?(Actors.seed())
    refute SystemActor.machinery?(%{name: :oban})
  end
end
