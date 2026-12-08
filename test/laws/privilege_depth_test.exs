# Lynx compiles only in the :laws env (its own compile step builds Lean), so the
# default suite must load this file without it.
if Code.ensure_loaded?(Lynx.Case) do
  defmodule AshPlatform.Laws.PrivilegeDepthTest do
    @moduledoc """
    What is proven: `AshPlatform.Security.Types.PrivilegeDepth` is a total order. Each depth
    covers itself; of every pair of distinct depths exactly the wider one covers the other;
    the three chains that matter are transitive; and `implied_by/1` returns exactly the
    depths `covers?/2` admits, widest first.

    The laws are concrete — one per depth, per pair, per chain — rather than quantified over
    a parameter. See the group's note on why quantification does not close.

    What is only measured: nothing in this group. Nothing here reads the store.
    """

    use ExUnit.Case, async: false
    use Lynx.Case

    alias AshPlatform.Security.Types.PrivilegeDepth

    laws "privilege depth" do
      cutoff_impls(Enumerable, except: [List])

      # Sorting reaches :lists' cycles, whose termination Lean cannot infer.
      termination_suffix(&:lists.keymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.rkeymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_1/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_2/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keymergel/4, ~LEAN"partial_fixpoint", recur: true)

      law(reflexive_basic,
        ensures: PrivilegeDepth.covers?(:basic, :basic) == true,
        proof: ~LEAN"decide"
      )

      law(reflexive_local,
        ensures: PrivilegeDepth.covers?(:local, :local) == true,
        proof: ~LEAN"decide"
      )

      law(reflexive_deep,
        ensures: PrivilegeDepth.covers?(:deep, :deep) == true,
        proof: ~LEAN"decide"
      )

      law(reflexive_global,
        ensures: PrivilegeDepth.covers?(:global, :global) == true,
        proof: ~LEAN"decide"
      )

      law(wider_local_covers_basic,
        ensures:
          PrivilegeDepth.covers?(:local, :basic) == true and
            PrivilegeDepth.covers?(:basic, :local) == false,
        proof: ~LEAN"decide"
      )

      law(wider_deep_covers_basic,
        ensures:
          PrivilegeDepth.covers?(:deep, :basic) == true and
            PrivilegeDepth.covers?(:basic, :deep) == false,
        proof: ~LEAN"decide"
      )

      law(wider_global_covers_basic,
        ensures:
          PrivilegeDepth.covers?(:global, :basic) == true and
            PrivilegeDepth.covers?(:basic, :global) == false,
        proof: ~LEAN"decide"
      )

      law(wider_deep_covers_local,
        ensures:
          PrivilegeDepth.covers?(:deep, :local) == true and
            PrivilegeDepth.covers?(:local, :deep) == false,
        proof: ~LEAN"decide"
      )

      law(wider_global_covers_local,
        ensures:
          PrivilegeDepth.covers?(:global, :local) == true and
            PrivilegeDepth.covers?(:local, :global) == false,
        proof: ~LEAN"decide"
      )

      law(wider_global_covers_deep,
        ensures:
          PrivilegeDepth.covers?(:global, :deep) == true and
            PrivilegeDepth.covers?(:deep, :global) == false,
        proof: ~LEAN"decide"
      )

      law(transitive_global_deep_basic,
        ensures:
          PrivilegeDepth.covers?(:global, :deep) == true and
            PrivilegeDepth.covers?(:deep, :basic) == true and
            PrivilegeDepth.covers?(:global, :basic) == true,
        proof: ~LEAN"decide"
      )

      law(transitive_global_local_basic,
        ensures:
          PrivilegeDepth.covers?(:global, :local) == true and
            PrivilegeDepth.covers?(:local, :basic) == true and
            PrivilegeDepth.covers?(:global, :basic) == true,
        proof: ~LEAN"decide"
      )

      law(transitive_deep_local_basic,
        ensures:
          PrivilegeDepth.covers?(:deep, :local) == true and
            PrivilegeDepth.covers?(:local, :basic) == true and
            PrivilegeDepth.covers?(:deep, :basic) == true,
        proof: ~LEAN"decide"
      )

      law(implied_by_basic,
        ensures: PrivilegeDepth.implied_by(:basic) == [:basic],
        proof: ~LEAN"decide"
      )

      law(implied_by_local,
        ensures: PrivilegeDepth.implied_by(:local) == [:local, :basic],
        proof: ~LEAN"decide"
      )

      law(implied_by_deep,
        ensures: PrivilegeDepth.implied_by(:deep) == [:deep, :local, :basic],
        proof: ~LEAN"decide"
      )

      law(implied_by_global,
        ensures: PrivilegeDepth.implied_by(:global) == [:global, :deep, :local, :basic],
        proof: ~LEAN"decide"
      )
    end
  end
end
