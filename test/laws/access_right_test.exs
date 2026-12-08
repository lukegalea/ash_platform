# Lynx compiles only in the :laws env (its own compile step builds Lean), so the
# default suite must load this file without it. `MIX_ENV=laws mix test --only laws`
# is the run that defines and verifies the group.
if Code.ensure_loaded?(Lynx.Case) do
  defmodule AshPlatform.Laws.AccessRightTest do
    @moduledoc """
    What is proven: the mask algebra of `AshPlatform.Security.AccessRight` — the round
    trip between verbs and a mask, membership, monotonicity, order independence, and that
    `all_mask/0` is every verb packed — for every input in the domain each law states.

    What is only measured: nothing in this group. `for_action_type/1` maps action types
    onto verbs and is exercised by the suite; the policy checks build `Ash.Expr` and read
    the resource DSL, and are outside these proofs.
    """

    use ExUnit.Case, async: false
    use Lynx.Case

    alias AshPlatform.Security.AccessRight

    defp valid?(verbs) do
      is_list(verbs) and verbs == Enum.uniq(verbs) and
        Enum.all?(verbs, &Enum.member?(AccessRight.verbs(), &1))
    end

    laws "access right" do
      # A protocol call reaches every consolidated implementation; these laws only walk
      # literal lists, so every implementation but List is unreachable by construction.
      cutoff_impls(Enumerable, except: [List])

      # Sorting reaches :lists' merge cycle, whose termination Lean cannot infer.
      termination_suffix(&:lists.keymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.rkeymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_1/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_2/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keymergel/4, ~LEAN"partial_fixpoint", recur: true)

      law(round_trip(verbs),
        requires: valid?(verbs),
        ensures:
          AccessRight.from_mask(AccessRight.to_mask(verbs)) ==
            Enum.sort_by(verbs, &AccessRight.bit/1),
        proof: ~LEAN"""
        simp [«round_trip:requires/1», «round_trip:ensures/1», «valid?/1»]
        """
      )

      law(granted_iff(mask, verb),
        requires: is_integer(mask) and mask >= 0 and Enum.member?(AccessRight.verbs(), verb),
        ensures:
          AccessRight.granted?(mask, verb) ==
            (Bitwise.band(mask, AccessRight.bit(verb)) != 0),
        proof: ~LEAN"""
        simp [«granted_iff:requires/2», «granted_iff:ensures/2»]
        """
      )

      law(monotone(verbs, others),
        requires:
          valid?(verbs) and valid?(others) and
            Enum.all?(verbs, &Enum.member?(others, &1)),
        ensures:
          Bitwise.band(AccessRight.to_mask(verbs), AccessRight.to_mask(others)) ==
            AccessRight.to_mask(verbs),
        proof: ~LEAN"""
        simp [«monotone:requires/2», «monotone:ensures/2», «valid?/1», «monotone/2»]
        """
      )

      law(commutative(verbs, others),
        requires: valid?(verbs) and valid?(others),
        ensures: AccessRight.to_mask(verbs ++ others) == AccessRight.to_mask(others ++ verbs),
        proof: ~LEAN"""
        simp [«commutative:requires/2», «commutative:ensures/2», «valid?/1»]
        """
      )

      law(all_mask,
        ensures: AccessRight.all_mask() == AccessRight.to_mask(AccessRight.verbs()),
        proof: ~LEAN"""
        simp [«all_mask:ensures/0»]
        """
      )
    end
  end
end
