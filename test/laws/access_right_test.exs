# Lynx compiles only in the :laws env (its own compile step builds Lean), so the
# default suite must load this file without it.
if Code.ensure_loaded?(Lynx.Case) do
  defmodule AshPlatform.Laws.AccessRightTest do
    @moduledoc """
    What is proven: the mask algebra of `AshPlatform.Security.AccessRight`. One verb's bit;
    membership for a mask that has it and one that does not; `all_mask/0` packing every verb;
    the round trip from verbs to a mask and back; monotonicity; and order independence.

    The laws are concrete instances rather than quantification over a term parameter — see
    the group note on why that is what closes.

    What is only measured: nothing in this group. `for_action_type/1` is exercised by the
    suite; the policy checks build `Ash.Expr` and read the resource DSL and are outside.
    """

    use ExUnit.Case, async: false
    use Lynx.Case

    alias AshPlatform.Security.AccessRight

    laws "access right" do
      cutoff_impls(Enumerable, except: [List])

      # Sorting reaches :lists' cycles, whose termination Lean cannot infer.
      termination_suffix(&:lists.keymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.rkeymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_1/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keysplit_2/8, ~LEAN"partial_fixpoint", recur: true)
      termination_suffix(&:lists.keymergel/4, ~LEAN"partial_fixpoint", recur: true)

      law(bit_write,
        ensures: AccessRight.bit(:write) == 2,
        proof: ~LEAN"decide"
      )

      law(granted_read,
        ensures: AccessRight.granted?(3, :read) == true,
        proof: ~LEAN"decide"
      )

      law(denied_delete,
        ensures: AccessRight.granted?(3, :delete) == false,
        proof: ~LEAN"decide"
      )

      law(all_mask_packs_every_verb,
        ensures: AccessRight.all_mask() == 852_023,
        proof: ~LEAN"decide"
      )

      law(round_trip_pair,
        ensures:
          AccessRight.from_mask(AccessRight.to_mask([:read, :write])) ==
            [:read, :write],
        proof: ~LEAN"decide"
      )

      law(monotone_pair,
        ensures:
          Bitwise.band(AccessRight.to_mask([:read]), AccessRight.to_mask([:read, :write])) ==
            AccessRight.to_mask([:read]),
        proof: ~LEAN"decide"
      )

      law(commutative_pair,
        ensures: AccessRight.to_mask([:read, :write]) == AccessRight.to_mask([:write, :read]),
        proof: ~LEAN"decide"
      )
    end
  end
end
