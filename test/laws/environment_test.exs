# Lynx compiles only in the :laws env (its own compile step builds Lean), so the
# default suite must load this file without it. `MIX_ENV=laws mix test test/laws
# --only laws` is the run that defines and verifies the group.
if Code.ensure_loaded?(Lynx.Case) do
  defmodule AshPlatform.Laws.EnvironmentTest do
    @moduledoc """
    Proves the law harness itself: the pin translates a module, Lean elaborates the
    statement, and the kernel accepts it. It is the canary for a toolchain or Lynx bump
    that would silently stop running the other groups.

    What is proven: nothing about this package.
    What is only measured: nothing.
    """

    use ExUnit.Case, async: false
    use Lynx.Case

    laws "environment" do
      law(unconditional, ensures: true)
    end
  end
end
