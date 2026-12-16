defmodule AshPlatform.Laws.PrivilegeDepthTest do
  @moduledoc """
  What is proven: `AshPlatform.Security.Types.PrivilegeDepth.covers?/2` on its whole domain.
  All sixteen pairs of the four depths: each depth covers itself, and of every distinct pair
  the wider covers the narrower while the narrower does not cover the wider. On a domain this
  small that is the same fact an exhaustive table test checks; the kernel is what checks it
  here.

  Not proven, and therefore not claimed: transitivity as a quantified statement, and
  `implied_by/1`. A law parameter is a `Lynx.Term`, so a `requires:` guard over a symbolic
  depth cannot be inverted; these laws are concrete instances instead.

  What is only measured: nothing in this group. Nothing here reads the store.
  """

  use ExUnit.Case, async: false
  use Lynx.Case

  alias AshPlatform.Security.Types.PrivilegeDepth

  laws "privilege depth" do
    cutoff_impls(Enumerable, except: [List])

    law(reflexive_basic,
      ensures: PrivilegeDepth.covers?(:basic, :basic) == true,
      proof: ~LEAN"""
      simp [«reflexive_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      """
    )

    law(reflexive_local,
      ensures: PrivilegeDepth.covers?(:local, :local) == true,
      proof: ~LEAN"""
      simp [«reflexive_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      """
    )

    law(reflexive_deep,
      ensures: PrivilegeDepth.covers?(:deep, :deep) == true,
      proof: ~LEAN"""
      simp [«reflexive_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      """
    )

    law(reflexive_global,
      ensures: PrivilegeDepth.covers?(:global, :global) == true,
      proof: ~LEAN"""
      simp [«reflexive_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      """
    )

    law(covers_local_covers_basic,
      ensures: PrivilegeDepth.covers?(:local, :basic) == true,
      proof: ~LEAN"""
      simp [«covers_local_covers_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_basic_does_not_cover_local,
      ensures: PrivilegeDepth.covers?(:basic, :local) == false,
      proof: ~LEAN"""
      simp [«covers_basic_does_not_cover_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_deep_covers_basic,
      ensures: PrivilegeDepth.covers?(:deep, :basic) == true,
      proof: ~LEAN"""
      simp [«covers_deep_covers_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_basic_does_not_cover_deep,
      ensures: PrivilegeDepth.covers?(:basic, :deep) == false,
      proof: ~LEAN"""
      simp [«covers_basic_does_not_cover_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_global_covers_basic,
      ensures: PrivilegeDepth.covers?(:global, :basic) == true,
      proof: ~LEAN"""
      simp [«covers_global_covers_basic:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_basic_does_not_cover_global,
      ensures: PrivilegeDepth.covers?(:basic, :global) == false,
      proof: ~LEAN"""
      simp [«covers_basic_does_not_cover_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_deep_covers_local,
      ensures: PrivilegeDepth.covers?(:deep, :local) == true,
      proof: ~LEAN"""
      simp [«covers_deep_covers_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_local_does_not_cover_deep,
      ensures: PrivilegeDepth.covers?(:local, :deep) == false,
      proof: ~LEAN"""
      simp [«covers_local_does_not_cover_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_global_covers_local,
      ensures: PrivilegeDepth.covers?(:global, :local) == true,
      proof: ~LEAN"""
      simp [«covers_global_covers_local:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_local_does_not_cover_global,
      ensures: PrivilegeDepth.covers?(:local, :global) == false,
      proof: ~LEAN"""
      simp [«covers_local_does_not_cover_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_global_covers_deep,
      ensures: PrivilegeDepth.covers?(:global, :deep) == true,
      proof: ~LEAN"""
      simp [«covers_global_covers_deep:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )

    law(covers_deep_does_not_cover_global,
      ensures: PrivilegeDepth.covers?(:deep, :global) == false,
      proof: ~LEAN"""
      simp [«covers_deep_does_not_cover_global:ensures/0», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«covers?/2», Elixir.AshPlatform.Security.Types.PrivilegeDepth.«rank/1», Erlang.erlang.«>=/2», Erlang.erlang.«is_map_key/2», Lynx.Term.mapLookup, Lynx.Term.mapLookup_cons, Lynx.Term.equalExact_eq_decide, Erlang.erlang.«==/2»]
      decide
      """
    )
  end
end
