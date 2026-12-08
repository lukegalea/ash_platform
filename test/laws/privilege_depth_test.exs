# Lynx compiles only in the :laws env (its own compile step builds Lean), so the
# default suite must load this file without it. `MIX_ENV=laws mix test --only laws`
# is the run that defines and verifies the group.
if Code.ensure_loaded?(Lynx.Case) do
  defmodule AshPlatform.Laws.PrivilegeDepthTest do
    @moduledoc """
    What is proven: `AshPlatform.Security.Types.PrivilegeDepth` is a total order —
    `covers?/2` is reflexive, antisymmetric and transitive, exactly one direction holds
    between distinct depths, and `implied_by/1` returns exactly the depths `covers?/2`
    admits, widest first.

    What is only measured: nothing in this group. Nothing here reads the store.
    """

    use ExUnit.Case, async: false
    use Lynx.Case

    alias AshPlatform.Security.Types.PrivilegeDepth

    @depths [:basic, :local, :deep, :global]

    defp depth?(depth), do: Enum.member?(@depths, depth)

    defp implied(depth) do
      @depths
      |> Enum.filter(&PrivilegeDepth.covers?(&1, depth))
      |> Enum.sort_by(&PrivilegeDepth.rank/1)
      |> Enum.reverse()
    end

    laws "privilege depth" do
      cutoff_impls(Enumerable, except: [List])

      # Sorting reaches :lists' merge cycle, whose termination Lean cannot infer.
      termination_suffix(&:lists.keymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.rkeymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_1/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_2/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keymergel/4, ~LEAN"partial_fixpoint", recur: true)

      law(reflexive(depth),
        requires: depth?(depth),
        ensures: PrivilegeDepth.covers?(depth, depth) == true,
        proof: ~LEAN"""
        simp [«reflexive:requires/1», «reflexive:ensures/1»]
        """
      )

      law(antisymmetric(a, b),
        requires: depth?(a) and depth?(b),
        ensures: (PrivilegeDepth.covers?(a, b) and PrivilegeDepth.covers?(b, a)) == (a == b),
        proof: ~LEAN"""
        simp [«antisymmetric:requires/2», «antisymmetric:ensures/2»]
        """
      )

      law(transitive(a, b, c),
        requires:
          depth?(a) and depth?(b) and depth?(c) and PrivilegeDepth.covers?(a, b) and
            PrivilegeDepth.covers?(b, c),
        ensures: PrivilegeDepth.covers?(a, c) == true,
        proof: ~LEAN"""
        simp [«transitive:requires/3», «transitive:ensures/3»] at *
        """
      )

      law(total(a, b),
        requires: depth?(a) and depth?(b) and a != b,
        ensures: PrivilegeDepth.covers?(a, b) != PrivilegeDepth.covers?(b, a),
        proof: ~LEAN"""
        simp [«total:requires/2», «total:ensures/2»]
        """
      )

      law(implied_by_exact(depth),
        requires: depth?(depth),
        ensures: PrivilegeDepth.implied_by(depth) == implied(depth),
        proof: ~LEAN"""
        simp [«implied_by_exact:requires/1», «implied_by_exact:ensures/1», «implied/1»]
        """
      )
    end
  end
end
