defmodule AshPlatform.Laws.PrivilegeDepthTest do
  @moduledoc """
  What is proven: `AshPlatform.Security.Types.PrivilegeDepth` is a total order. Each depth
  covers itself; of every pair of distinct depths the wider one covers the other and the
  narrower one does not; the three chains that matter are transitive; and `implied_by/1`
  returns exactly the depths `covers?/2` admits, widest first.

  The laws are concrete instances — one per depth, per pair, per chain — rather than
  quantifying over a term parameter. Lynx models terms, not Elixir types, so a quantified
  `requires:` guard compares a symbolic atom against the depth list and no tactic can
  invert it.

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
      proof: ~LEAN"""
      simp [«reflexive_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      """
    )

    law(reflexive_local,
      ensures: PrivilegeDepth.covers?(:local, :local) == true,
      proof: ~LEAN"""
      simp [«reflexive_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      """
    )

    law(reflexive_deep,
      ensures: PrivilegeDepth.covers?(:deep, :deep) == true,
      proof: ~LEAN"""
      simp [«reflexive_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      """
    )

    law(reflexive_global,
      ensures: PrivilegeDepth.covers?(:global, :global) == true,
      proof: ~LEAN"""
      simp [«reflexive_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      """
    )

    law(covers_local_covers_basic,
      ensures: PrivilegeDepth.covers?(:local, :basic) == true,
      proof: ~LEAN"""
      simp [«covers_local_covers_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_basic_does_not_cover_local,
      ensures: PrivilegeDepth.covers?(:basic, :local) == false,
      proof: ~LEAN"""
      simp [«covers_basic_does_not_cover_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_deep_covers_basic,
      ensures: PrivilegeDepth.covers?(:deep, :basic) == true,
      proof: ~LEAN"""
      simp [«covers_deep_covers_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_basic_does_not_cover_deep,
      ensures: PrivilegeDepth.covers?(:basic, :deep) == false,
      proof: ~LEAN"""
      simp [«covers_basic_does_not_cover_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_global_covers_basic,
      ensures: PrivilegeDepth.covers?(:global, :basic) == true,
      proof: ~LEAN"""
      simp [«covers_global_covers_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_basic_does_not_cover_global,
      ensures: PrivilegeDepth.covers?(:basic, :global) == false,
      proof: ~LEAN"""
      simp [«covers_basic_does_not_cover_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_deep_covers_local,
      ensures: PrivilegeDepth.covers?(:deep, :local) == true,
      proof: ~LEAN"""
      simp [«covers_deep_covers_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_local_does_not_cover_deep,
      ensures: PrivilegeDepth.covers?(:local, :deep) == false,
      proof: ~LEAN"""
      simp [«covers_local_does_not_cover_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_global_covers_local,
      ensures: PrivilegeDepth.covers?(:global, :local) == true,
      proof: ~LEAN"""
      simp [«covers_global_covers_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_local_does_not_cover_global,
      ensures: PrivilegeDepth.covers?(:local, :global) == false,
      proof: ~LEAN"""
      simp [«covers_local_does_not_cover_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_global_covers_deep,
      ensures: PrivilegeDepth.covers?(:global, :deep) == true,
      proof: ~LEAN"""
      simp [«covers_global_covers_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_deep_does_not_cover_global,
      ensures: PrivilegeDepth.covers?(:deep, :global) == false,
      proof: ~LEAN"""
      simp [«covers_deep_does_not_cover_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(transitive_global_deep_basic,
      ensures: PrivilegeDepth.covers?(:global, :basic) == true,
      proof: ~LEAN"""
      simp [«transitive_global_deep_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(transitive_global_local_basic,
      ensures: PrivilegeDepth.covers?(:global, :basic) == true,
      proof: ~LEAN"""
      simp [«transitive_global_local_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(transitive_deep_local_basic,
      ensures: PrivilegeDepth.covers?(:deep, :basic) == true,
      proof: ~LEAN"""
      simp [«transitive_deep_local_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Erlang.erlang.«==/2»]
      decide
      """
    )

    law(implied_by_basic,
      ensures: PrivilegeDepth.implied_by(:basic) == [:basic],
      proof: ~LEAN"""
      simp [«implied_by_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«implied_by/1», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Elixir.Enum.«filter/2», Elixir.Enum.«sort_by/2», Elixir.Enum.«map/2», Erlang.erlang.«>=/2», Erlang.erlang.«=<"/2», Erlang.erlang.«-/1», Erlang.erlang.«==/2»]
      """
    )

    law(implied_by_local,
      ensures: PrivilegeDepth.implied_by(:local) == [:local, :basic],
      proof: ~LEAN"""
      simp [«implied_by_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«implied_by/1», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Elixir.Enum.«filter/2», Elixir.Enum.«sort_by/2», Elixir.Enum.«map/2», Erlang.erlang.«>=/2», Erlang.erlang.«=<"/2», Erlang.erlang.«-/1», Erlang.erlang.«==/2»]
      """
    )

    law(implied_by_deep,
      ensures: PrivilegeDepth.implied_by(:deep) == [:deep, :local, :basic],
      proof: ~LEAN"""
      simp [«implied_by_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«implied_by/1», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Elixir.Enum.«filter/2», Elixir.Enum.«sort_by/2», Elixir.Enum.«map/2», Erlang.erlang.«>=/2», Erlang.erlang.«=<"/2», Erlang.erlang.«-/1», Erlang.erlang.«==/2»]
      """
    )

    law(implied_by_global,
      ensures: PrivilegeDepth.implied_by(:global) == [:global, :deep, :local, :basic],
      proof: ~LEAN"""
      simp [«implied_by_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«implied_by/1», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Elixir.Enum.«filter/2», Elixir.Enum.«sort_by/2», Elixir.Enum.«map/2», Erlang.erlang.«>=/2», Erlang.erlang.«=<"/2», Erlang.erlang.«-/1», Erlang.erlang.«==/2»]
      """
    )
  end
end
