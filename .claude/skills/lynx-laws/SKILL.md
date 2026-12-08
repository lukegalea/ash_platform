---
name: lynx-laws
description: "Use when writing, running, reviewing or debugging a Lynx law in this package — stating the law, choosing the tactic, cutting off the standard library, or deciding whether a claim is provable at all. Also use before proposing that a law about this package is 'easy'."
---

# Lynx laws in ash_platform

A law is Elixir code in `laws/`, translated together with its callees and everything
those reach — **including Elixir and Erlang's standard library** — and proved by Lean's
kernel. `mix help Lynx` is the reference; this file is what the programme measured.

## Run

```sh
MIX_ENV=laws mix test laws --only laws          # needs elan; `lake` builds deps/lynx/Lean
LYNX_CACHE=0 MIX_ENV=laws mix test laws --only laws   # never trust the cache when debugging
LYNX_DEBUG=lean MIX_ENV=laws mix test laws --only laws # translated .lean + timings
```

Lynx compiles only in `:laws`, and its own compile step runs `lake build`, so elan must
exist before `mix deps.compile`. Never add it to `:test`: the default suite must stay
Lean-free. Laws live **outside `test/`** — a `Code.ensure_loaded?` guard in a test file
does not work, because Elixir compiles the `if` body and a `:test` build then fails on
`use Lynx.Case`.

## Before writing a proof

1. **Read the corpus.** `deps/lynx/examples/` is the closest thing to reusable proof text:
   `elixir/` (`string`, `range`, `integer`, `calendar_iso`, `float`), `otp/` (`array`,
   `base64`), `deps/` (`decimal`, `nimble_pool`), `concurrency/`, `model_checker/`, and
   `errors/` for what a failing translation and a failing proof look like. `sum.exs` and
   `reverse.exs` are the smallest worked proofs.
2. **Search Lean's libraries before writing a lemma.** Core, `Std` and Batteries (List
   permutation, set correctness, scan/fold equivalence) already prove most list algebra.
   Writing a 200-line proof of something Batteries has is the commonest waste.
3. **Only the *statements* transfer from other projects** (Cedar, Aeneas, anneal, h5i,
   vero). A proof about someone else's parser says nothing about ours — Lynx already models
   our stdlib, and a proof is about *this* code at *this* commit.

## Stating the law

- **Quantify over a finite, enumerable domain or use concrete instances.** A law parameter
  is a `Lynx.Term`, not an Elixir type: a `requires:` guard like `x in @domains` unfolds to
  `Enum.member?/2` against a *symbolic* term, which no tactic can invert and no case split
  can exhaust. That is why the depth and mask laws are one per depth, per pair, per mask.
- **One claim per law.** `and` in `ensures:` compiles to `:erlang.andalso`, which `simp`
  will not rewrite; split into one law per direction.
- **State the boundary in the moduledoc**: what is proven, and what is only measured
  (queries, SQL, time, anything behind a socket). Laws whose callee is a query are not laws.
- **`reaches:` holds in Lynx's model of Erlang/OTP**, not necessarily in real OTP. Say so
  when a law depends on it.
- **Never weaken a law to make a proof pass.** If it will not close, report it with the goal
  state and ask; the law text is approved before the proof is written.

## Proving it

- The workhorse is
  `simp [«law:ensures/n», «Mod.f/n», Erlang.erlang.«op/n»]` — the law's `ensures` function
  plus the translated clauses it calls.
- `decide` does **not** reduce the translated `do`-block. It is only for a residual literal
  comparison (`⊢ compare 2 1 = Ordering.lt`), and **only after** `simp` has left it: an
  extra tactic on a solved goal fails with "No goals to be solved", which reads like a
  broken proof.
- Reflexivity closes with `simp` alone; a comparison between *distinct* values needs
  `simp` then `decide`.
- Unbounded call depth (recursion, `Enum` folds, sends) makes the runner state the law as
  `∃ bound, ∀ depth, …`; `lynx_check` rejects that shape (upstream josevalim/lynx#53). The
  induction principle `«f/n».induct` and `partial_fixpoint`'s `fixpoint_induct` are the
  tools — see `examples/reverse.exs` and `examples/sum.exs`.

## Making code translatable

- `map[key]` compiles to `Access.get/2`, which drags
  `Access → Exception → Kernel → Inspect → protocols` into the translation and fails with
  `cyclic module call`. Replace it with clause-generated accessors
  (`for {k, v} <- @map, do: def f(unquote(k)), do: unquote(v)`); `map.field` and
  `is_map_key/2` are fine.
- Protocol dispatch reaches every consolidated implementation:
  `cutoff_impls(Enumerable, except: [List])` in the group, and only the implementations the
  law's inputs can actually produce may stay.
- `Enum.sort_by` additionally needs `termination_suffix` with `partial_fixpoint` on the
  `:lists` cycles (`keymerge3_1`, `rkeymerge3_1`, `keysplit_1`, `keysplit_2`, `keymergel`).
- A cutoff must be **unreachable for the law's inputs**; cutting off something the code
  calls makes the proof fail, not pass.
- Seams that make code translatable are behaviour-preserving refactors and land **before**
  the law, as their own change.

## Review checklist

- [ ] Law text approved on its ticket before the proof was written
- [ ] `requires:` has a concrete witness; the domain is finite or the law is concrete
- [ ] moduledoc states what is proven and what is measured, and any `reaches:` caveat
- [ ] the group's `cutoff_impls` / `termination_suffix` are justified by the inputs
- [ ] `MIX_ENV=laws mix test laws --only laws` green with `LYNX_CACHE=0`
- [ ] no law narrowed, no `trust: :native` in a committed law
