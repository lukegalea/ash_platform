defmodule AshPlatform.Laws.EnvironmentTest do
  @moduledoc """
  Proves the law harness itself: the pin translates a module, Lean elaborates the
  statement, and the kernel accepts it. It is the canary for a toolchain or Lynx bump
  that would silently stop running the other groups.

  Lives outside `test/` because only `MIX_ENV=laws` compiles Lynx (its own compile step
  builds Lean): `MIX_ENV=laws mix test laws --only laws` is the proof run, and the default
  suite never loads these files.

  What is proven: nothing about this package.
  What is only measured: nothing.
  """

  use ExUnit.Case, async: false
  use Lynx.Case

  laws "environment" do
    law(unconditional, ensures: true)
  end
end
