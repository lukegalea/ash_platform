defmodule AshPlatform.Laws.AccessRightTest do
  @moduledoc """
  What is proven: the mask algebra of `AshPlatform.Security.AccessRight`. One verb's bit;
  membership for a mask that has it and one that does not.

  Not yet proven, and therefore not here: `all_mask/0`, the round trip from verbs to a mask
  and back, monotonicity and order independence. Each folds through `Enum.reduce`/`filter`,
  which is the induction class the notes describe.

  Concrete instances rather than quantification over a term parameter: Lynx models terms,
  not Elixir types, so the quantified form's `requires:` guard cannot be inverted.

  What is only measured: nothing in this group. `for_action_type/1` is exercised by the
  suite; the policy checks build `Ash.Expr` and read the resource DSL and are outside.
  """

  use ExUnit.Case, async: false
  use Lynx.Case

  alias AshPlatform.Security.AccessRight

  laws "access right" do
    cutoff_impls(Enumerable, except: [List])

    # Sorting and comprehensions reach :lists' cycles, whose termination Lean cannot infer.
    termination_suffix(&:lists.keymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
    termination_suffix(&:lists.rkeymerge3_1/10, ~LEAN"partial_fixpoint", recur: true)
    termination_suffix(&:lists.keysplit_1/8, ~LEAN"partial_fixpoint", recur: true)
    termination_suffix(&:lists.keysplit_2/8, ~LEAN"partial_fixpoint", recur: true)
    termination_suffix(&:lists.keymergel/4, ~LEAN"partial_fixpoint", recur: true)

    law(bit_write,
      ensures: AccessRight.bit(:write) == 2,
      proof: ~LEAN"""
      simp [«bit_write:ensures/0», Elixir.AshPlatform.Security.AccessRight.«bit/1», Erlang.erlang.«==/2»]
      """
    )

    law(granted_read,
      ensures: AccessRight.granted?(3, :read) == true,
      proof: ~LEAN"""
      simp [«granted_read:ensures/0», Elixir.AshPlatform.Security.AccessRight.«granted?/2», Elixir.AshPlatform.Security.AccessRight.«bit/1», Erlang.erlang.«band/2», Erlang.erlang.«/=/2», Erlang.erlang.«is_integer/1», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      """
    )

    law(denied_delete,
      ensures: AccessRight.granted?(3, :delete) == false,
      proof: ~LEAN"""
      simp [«denied_delete:ensures/0», Elixir.AshPlatform.Security.AccessRight.«granted?/2», Elixir.AshPlatform.Security.AccessRight.«bit/1», Erlang.erlang.«band/2», Erlang.erlang.«/=/2», Erlang.erlang.«is_integer/1», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      """
    )

    law(all_mask_packs_every_verb,
      ensures: AccessRight.all_mask() == 852_023,
      proof: ~LEAN"""
      simp [«all_mask_packs_every_verb:ensures/0», Elixir.AshPlatform.Security.AccessRight.«all_mask/0», Elixir.AshPlatform.Security.AccessRight.«verbs/0», Elixir.AshPlatform.Security.AccessRight.«to_mask/1», Elixir.AshPlatform.Security.AccessRight.«bit/1», Erlang.erlang.«bor/2», Erlang.erlang.«==/2»]
      """
    )

    law(monotone_pair,
      ensures:
        Bitwise.band(AccessRight.to_mask([:read]), AccessRight.to_mask([:read, :write])) ==
          AccessRight.to_mask([:read]),
      proof: ~LEAN"""
      simp [«monotone_pair:ensures/0», Elixir.AshPlatform.Security.AccessRight.«to_mask/1», Elixir.AshPlatform.Security.AccessRight.«bit/1», Erlang.erlang.«bor/2», Erlang.erlang.«band/2», Erlang.erlang.«==/2»]
      """
    )

    law(commutative_pair,
      ensures: AccessRight.to_mask([:read, :write]) == AccessRight.to_mask([:write, :read]),
      proof: ~LEAN"""
      simp [«commutative_pair:ensures/0», Elixir.AshPlatform.Security.AccessRight.«to_mask/1», Elixir.AshPlatform.Security.AccessRight.«bit/1», Erlang.erlang.«bor/2», Erlang.erlang.«==/2»]
      """
    )

    law(round_trip_pair,
      ensures: AccessRight.from_mask(AccessRight.to_mask([:read, :write])) == [:read, :write],
      proof: ~LEAN"""
      simp [«round_trip_pair:ensures/0», Elixir.AshPlatform.Security.AccessRight.«from_mask/1», Elixir.AshPlatform.Security.AccessRight.«to_mask/1», Elixir.AshPlatform.Security.AccessRight.«granted?/2», Elixir.AshPlatform.Security.AccessRight.«bit/1», Elixir.AshPlatform.Security.AccessRight.«verbs/0», Erlang.erlang.«bor/2», Erlang.erlang.«band/2», Erlang.erlang.«==/2», Elixir.Enum.«filter/2», Elixir.Enum.«sort_by/2»]
      """
    )
  end
end
