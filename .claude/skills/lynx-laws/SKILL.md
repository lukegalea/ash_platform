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
4. **Check a lemma is public before calling it missing.** `Lynx.Term.Bitstring.pack_toBits`
is `@[simp] public` (`Bitstring.lean:119`); a loop that survives it is the
pattern/construction interaction, not an unexported lemma. Read the module's
`public theorem` lines before asking upstream for anything.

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
- **Keep law literals under 32 bytes when the value does not matter.** Lynx pools string,
  binary, list and tuple literals of 32 bytes or more into `lynx_literal_<md5>` definitions;
  `simp` will not unfold one unless you name it, so a `match` on it stays stuck. A one-byte
  `"x"` stays inline as a constructor, and the match reduces.
- **A symbolic binary parameter hits the callee's `is_binary` guard as a stuck `match`.**
  `cases` applies to a term in the goal, not to a `match` inside the translated `do`-block;
  `split` on that match produces the impossible branch, whose witness is only the pooled
  literal's name. Either make the id concrete, or shape `requires:` so the split can use it.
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
- `decide` is a sound oracle: give it a provable statement over a finite enumeration and
  it closes it; give it a *false* statement and it reports the proposition false. When
  `decide` says a table law is false, the statement is wrong — check the statement, not
  the tactic.
- **Simp's discrimination trees match terms, not arithmetic.** A lemma stated with
  `(n + 1)` never fires on a numeral `3` — unfold the definition instead
  (`simp only [List.take, List.drop]` unrolls both). Guard compositions loop:
  `take_append` without `append_nil`, and `hofBits` in the forward direction where the
  stage needs `← hofBits`. A `simp` that reports "maximum number of steps exceeded" at
  any budget is looping, not slow: find the pair, split into staged `simp only` runs.
- Unbounded call depth (recursion, `Enum` folds, sends) makes the runner state the law as
  `∃ bound, ∀ depth, …`; `lynx_check` rejects that shape (upstream josevalim/lynx#53). The
  induction principle `«f/n».induct` and `partial_fixpoint`'s `fixpoint_induct` are the
  tools — see `examples/reverse.exs` and `examples/sum.exs`.
- **A law whose code calls function values (closures — `Enum.map_join`, `Enum.map` with a
  fn) must consume the depth binder.** The generated `@[simp]` dispatcher lemmas in the
  dump (`Erlang/program.lean`, e.g. `«Elixir.Enum:-map_join/3-fun-0-/1».pure`) have the
  form `(Dispatcher.ofTable table (depth + 1)).pure … = …`; against a *bare* depth
  variable they never match, and every dispatcher bind in the goal stays stuck. Open the
  proof with a bound of one and case the depth once:
  `exact ⟨1, fun depth hdepth => by cases depth with | zero => omega | succ k => …` — the
  zero case is `omega` on `hdepth`, and the whole tactic block runs at `k + 1`, which the
  lemmas match. Pure entries (`FunEntry.pure` — a fn that calls no other fn) reduce at
  *any* depth through `Lynx.Dispatcher.pure_pure`; only `apply`/`effectful` entries need
  the successor shape. The entry facts themselves (`find table "Mod" "name" arity =
  some …`) are pre-proved in the dump as `«Mod:name/arity».entry` — never discharge them
  with a `by simp` inside a simp argument: those run before unification makes the terms
  concrete.
- **Close impossible equalities with concrete postlude lemmas, not discharges.** A guard
  like `if { data := List.drop k (pack bits) } = ByteArray.empty then 0 else …` dies by
  proving, once, `¬(drop k (pack bits) = empty)` for *this proof's exact packed term*
  (see `hguard4/6/8/10` in the UUID postlude). The generic version needs a side condition
  whose `by simp` proof cannot see the concrete term; the concrete version fires by
  pattern match alone.
- `Fin n` enumeration plus `decide` proves any table of up to a few hundred concrete
  rows, including tables of `Except Term` results — given a `DecidableEq Term`, which the
  postlude below builds.

## Postludes

`postlude "dir"` (in the laws group) loads every Lean module in `laws/<dir>/` after the
translated definitions and imports it into every law proof. This is the **only** way to
ship an `instance` (e.g. `DecidableEq Term`) or a context-free lemma a proof needs: a
tactic block cannot declare them. Rules the hard way:

- Postlude diagnostics are **fatal** — a warning-free file or the run fails. Wrap any
  possibly-redundant tactic in `first | … | skip`.
- Build instances from Lynx's own predicates: `DecidableEq Term` from
  `Term.identical` + `Term.eq_of_identical` + reflexivity lemmas (`identical_self` and
  friends, proven by structural recursion). With it, `decide` closes `Fin 256`
  enumerations of `Except Term` equalities — the decode-table proofs.
- The bit-layer toolkit that closed the UUID slices: `integerBits v (w1+w2) false =
  integerBits (v >>> w2) w1 false ++ integerBits v w2 false` (via `List.range_append`,
  `List.map_congr_left`, `Int.shiftRight_add`), and
  `decodeInteger (integerBits v w false) = v` for `v < 2^w` (induction on `w` with a
  snoc decomposition `integerBits v (w+1) = integerBits (v >>> 1) w ++ [v % 2 == 1]`,
  `List.foldl_append`, `Int.natCast_emod` for the casted last bit). `Nat.shiftRight_add`
  does not fire here — the terms are `Int` casts.
- Postlude modules may `public import` the group's translated modules, so a lemma may
  speak about the proof's exact terms (the `hguard` lemmas).
- After editing a postlude, rerun the mix law once before any tooling touches the dump:
  the `.olean` must be newer than the source, or Lean's server rebuilds — and clobbers —
  it.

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
- **Keep maps out of the proof path.** A `%{...}` pattern translates the field access to
  `Lynx.Term.getMapKeys` — a `List.find?` over `(Term × Term)` entries with
  `decide (compareExact …)` that stays open because term comparison carries fuel. Pass the
  fields as separate arguments to the pure function the law calls; let the map live in the
  DSL-reading half.
- **A comprehension is a dispatched fold.** `for` with a filter generator translates to
  `Enum.reduce/3` over a term-level function value plus `Lynx.Dispatcher.ofTable … depth`,
  so the goal needs a fuel bound. Write the walk as a self-recursive function over the list
  and the proof gets the function's own induction principle instead.
- **A worked cutoff rung list for error paths** (`uuid_v8.ex`-shaped code): the `raise
  ArgumentError … inspect(…)` sites need `cutoff &Elixir.Kernel.inspect/1`,
  `cutoff &Elixir.Kernel.inspect/2`, `cutoff Elixir.String.Chars`, and
  `cutoff Elixir.ArgumentError` (the raise builds its exception through `Kernel.struct!/2`,
  a cycle `ArgumentError → Kernel → ArgumentError`); `Enum`'s fast-path clauses for a
  `%Range{}` then need `cutoff Elixir.Range`. Each is unreachable for a well-formed input,
  and the moduledoc should say so.
- **Every new `laws/*.exs` carries its SPDX header at creation.** The REUSE job fails the
  whole run for one unlicensed file; the header is two comment lines.

### A rescue is not translatable; seam it off

`Base.decode16/2` is `decode16!/2` inside a `rescue`, and modelling a rescue needs the
exception struct (`ArgumentError`) and the `Kernel.struct!/2` it is built through -
both cycle with `Inspect` and have to be cut. With them cut the rescue's match is
opaque, so nothing after it can be decided and no law about the value can close.
Replace the call with the direct loop: the same digits, the same accepted cases, the
same `:error` - worked example: `UuidV8`'s `bytes/1` using `decode_hex/1` where
`strip_hyphens/1` already documents the same move for `String.replace/3`.

### Recursion shape decides whether a concrete computation proves at all

A binary-tail recursion is well founded - Lean emits `termination_by sizeOf _0` - and no
tactic unfolds it definitionally, so `rfl` fails and `simp` either loops or spends its step
budget on the `sizeOf` side conditions. A **list** recursion is structural and reduces
definitionally. In `UuidV8`, `bytes/1` was rewritten to decode from
`:binary.bin_to_list/1` through a list recursion for exactly this reason, and the
`decode-error` law then closed with `refine ⟨0, fun depth hdepth => ?_⟩; rfl` - a closed,
concrete ensures needs no tactic search at all once the recursion is structural.

Two consequences worth checking before a proof is attempted:

- `laws "…", options: [maxRecDepth: 200_000, maxHeartbeats: 4_000_000]` sets Lean options
  at the top of every translated module. `maximum recursion depth` and heartbeat walls are
  configuration, not necessarily design.
- `Enum.any?/2`, `Enum.sum/1` and `Enum.map_reduce/3` dispatch term-level functions, and
  the generic `Enum.sum/1` clause carries a `Range` fast path (`getMapKeys`,
  `Range.size/1`). In law-path code prefer a list walk; where a closure must stay, Lynx's
  generated per-entry `«…-fun-N-».pure`/`.call` lemmas are `@[simp]` - list them and they
  resolve the dispatch.

## The proof loop, tooling

- **Get a language server before grinding goals.** `lean-lsp-mcp` (via `uvx`, with elan
  on its PATH) turns a 60–85 s mix run into a ~3 s tactic experiment. Setup facts that
  cost a session to learn:
  - `LEAN_PROJECT_PATH` must contain `lean-toolchain` **and** a lakefile. A mix repo has
    only the first: drop a minimal `lakefile.toml` at the repo root and git-ignore it
    locally (`.git/info/exclude`), never commit it.
  - `lake serve` **drops** an inherited `LEAN_PATH` (`lake env` appends it — different
    code path). Wrap `lake` with a script that exports the search paths, or the server
    elaborates against nothing.
  - Lynx deletes and recreates the dump directory on every run, which breaks file
    watchers: the server keeps elaborating a stale in-memory buffer and reports goals
    that no longer exist. After every mix run, copy the fresh dump to a **new filename**
    (`_laws-t<n>.lean`) and work there. Never point Lean tooling at the dump's `.lean`
    sources — the server rebuilds and destroys the generated `.olean`s; mirror oleans to
    a source-free directory if tooling needs imports.
  - `lean_multi_attempt` runs snippets in scratch documents that do **not** have the
    proof's local `have`s — useless mid-proof. The reliable loop is: edit the tactic line
    in the working copy, then `lean_goal` at that line.
  - `lean_run_code` is the fastest loop for **context-free** postlude lemmas (imports +
    the theorem; ~3 s per iteration). Develop there, land in the postlude, rerun the law
    once to rebuild the `.olean`.
- Development order that worked: read the residual goal with the residual-printing trick
  (replace a hook tactic with `omega` and read the printed goal), identify each layer's
  exact term shapes, prove the layer lemmas context-free in the LSP, land them, then
  drive the in-mix proof. The residual is huge but repetitive — the `integerBits`/`pack`
  assembly (the "ASM") repeats verbatim in every subterm.
- A `decide` over `Fin n` evaluates `i.val / k` numerically per instance — table
  statements must be stated in the exact Nat form the table rows produce, or `decide`
  reports the proposition *false* (a sound oracle, a confusing error).

### Stage reductions so no recursive function unfolds on a symbolic argument

A recursive def's equation exposes the recursive call inside the pattern match; if the
argument is still symbolic (`ofBits (… drop 8)`, `strip_hyphens (rest)`), `simp`
unfolds forever - `maximum recursion depth has been reached` is the symptom of a loop,
not of a deep but finite computation. Unfold the non-recursive surface first (law,
arms, decode, split, bytes), reduce the argument to a constructor, then unfold the
recursion. `simp only` does not unfold Lynx's `do`-block defs (`made no progress`);
plain `simp` with the names does. When a loop survives every public lemma, the next
move is a postlude lemma for one step or a simp trace - not more lemmas piled on.

### A concrete computation is only worth reducing when every layer is structural

`rfl` on `Lynx.apply «law:ensures/0» …` proves the whole closed computation when each
function it reaches is structural; add `lynx_literal_<…>` to the simp set first (pooled
literals are opaque `def`s), then the defs in dependency order. When it still stops, read
the *head* of the residual - the first unreduced call names the missing model, not the
symptom. `:erlang.list_to_binary/1` is not translated; `iolist_to_binary/1` reaches
`Conversions.iodataBytes` and `Bitstring.pack`, whose `BitVec`/`ByteArray` construction is
shallow-`have` work, not a simp set.

### Getting a `rw`-able equation out of a defeq lemma

A lemma whose `rw` fails on `128` vs `16 + 112`, or on `OfNat` vs `Nat.cast` literals, is
still applicable by defeq (`exact lemma ...`). In a big goal, use it through a `show`:

```
rw [show <the goal's own syntax for the matching term> = some (_, _) from
      Lynx.Term.Bitstring.matchInteger_big (N : Nat) 16 112]
```

The `show` type is checked up to defeq, the `_` holes are filled from the lemma, and the
equation's left side is written in the goal's syntax, so `rw` matches. `matchInteger_big`
(taking `Nat` and `left + right`) is how `split`'s seven fields are extracted, one step per
field; `dsimp only` between steps substitutes the `match some (v, rest) with` bindings.

Two more that cost runs: core `Except.bind` has **no** simp lemma - put `Except.bind` (the
def) in the set - and `integerBits N 0 false = []` closes by `rfl`.

A law-path helper that builds one integer and emits a single `<<n::size>>` beats a per-byte
binary accumulator: fewer BIFs, and the `integerBits`/`ofBits` shape the packer's own law
already proves.

### Reading a payload out of a built binary

After the fields are extracted, a payload built from `<<a::20, b::12, c::62>>` is
`ofBits (A ++ (B ++ C))`. What closed the read, in order:

- rewrite the *argument* of a pad-check `match` (`have hz : integerBits N 0 false = [] := rfl`,
  `simp only [hz]`), never the `match` itself - the goal's matcher is another auxiliary
  definition and `rw` will not find a `have`'s copy;
- unfold `ofBits` (with `pack_bitSize`, `pack_size`, `bitSize`) in a **second** `simp`, after
  the first has built the payload; earlier unfolding turns `ofBits (A ++ B)` into
  `bitstring (pack ..)` and `matchInteger_prefix` no longer applies;
- apply `matchInteger_prefix (A ++ B) C` after `List.append_assoc`, rewriting the head's length
  (`simp`) and decoded value (`decide +kernel`: no extra axiom) into it, then run the same
  `simp [ofBits] at h` the goal went through so its `6 : Fin 8` last-bits form matches;
- a leftover `56 + ↑↑6` is `have hf : ((6 : Fin 8) : Nat) = 6 := rfl` plus `Int.natCast_add`;
  `matchInteger_big 0 62 0` reads a zero tail; literal Int arithmetic is `decide`.

## When the kernel, not the tactics, is the wall

A proof can elaborate and still fail at the kernel, or pass Lean's kernel and fail an
independent one. What each symptom meant here:

- **`(kernel) deep recursion detected`**, minutes after the last tactic ran. Two causes:
  - a `generalize hN : (big expression) = N` in the proof body: the kernel beta-reduces the
    `fun N => ...` application and substitutes the explicit expression back into every
    `rw` and `simp` step, so it reasons about the expression, not about a variable. Fix:
    make `N` a theorem parameter (`theorem split_gen (m N : Nat) (facts about N) : ...`) and
    keep the thin wrapper that supplies the expression separate;
  - a proof body of several dozen sequential steps in one theorem. Fix: move independent
    facts into postlude lemmas.
  To find which step, put `sorry` after a prefix and delete the rest of the case: a clean
  prefix reports `unexpected axiom: sorryAx` in seconds, a bad one the kernel error in
  minutes.
- **A postlude** (`postlude "dir"`, a directory of Lean modules loaded after the translated
  ones) holds lemmas about the translated functions. Names live in the translated module's
  namespace (`Elixir.AshStrangler.UuidV8.lemma`), so the law refers to them in full. Every
  `.lean` file in the directory is loaded for the group, so give each group its own directory
  and keep a heavy lemma out of the directory another group loads: a group's export, and so
  its independent check, contains every postlude declaration.
- **`con-leche`/`con-ron`: `fuel exhausted: whnfCore`** while Lean's kernel, `lean4lean` and
  `nanoda` accept. Upstream documents this as a bound on those two checkers, not a rejection.
  `lean4lean` printing a declaration with a time in seconds (`took 12156`) points at the
  heavy one. `lake check --paranoid` exits non-zero on such a group; say so in the moduledoc
  rather than hiding it.
- **`decide` and `rfl` on translated data** are kernel computations: prefer the library
  lemma (`matchEnd_bits`, `List.eq_nil_of_length_eq_zero (by simp)`, `Nat` casts by `simp`).
- **`omega` over the big constants of a packed layout** (`2^100 + a * 2^80 + ...`) needs the
  fields as bounded variables: state a general lemma over `a b : Nat` with `a < 2^20`,
  `b < 2^12`, `simp only [Nat.shiftRight_eq_div_pow, Nat.reducePow]`, then `omega`; with
  `m / 4096` and `m % 4096` left in, `omega` reports counterexamples that are not real.

Three recurring shapes:

- **An `is_binary/1` guard** compiles to an alias match `v@h:(bitstring bytes 0 valid)`. Prove
  `∃ bytes valid, ofBits (integerBits N 128 false) = bitstring bytes 0 valid` once
  (`unfold ofBits; congr 1; exact Fin.ext hl`), `rw` it, reduce the bind, `rw` it back so the
  later `matchInteger` lemmas still see `ofBits`.
- **One theorem per extraction step**: `matchInteger_big N 16 112` stated with the literals
  `128`/`16` as its own small theorem, then `rw [step N]`. Stating the `128 = 16 + 112`
  defeq inside a large goal is what the kernel pays for.
- **A seam moves the translation**: a law that names `«split/1»` in its `simp` set stops
  unfolding when `decode/4` calls a new function. After any seam, rerun every law that
  reaches the function with `LYNX_CACHE=0`, and add the new names to its set.

## Term shapes and matching (each of these cost a proof)

- **Int literals vs Nat casts.** A lemma stated with `(width := ^w)` (a `Nat.cast`)
  never matches a goal term carrying the `Int` literal (`Lynx.Term.integer 32`), even
  though `rfl` proves them equal. Normalize once, before the lemma stage:
  `rw [show Lynx.Term.integer 32 = Lynx.Term.integer ((32 : Nat)) from rfl]`. The same
  applies to `(31 : Int) = Int.ofNat 31` when a `match` needs the `ofNat` view to iota.
- **A guarded stage with an unknown name is silently dead.**
  `first | simp only [SomeName] | skip` swallows the *elaboration* error too: a wrong or
  missing lemma name (`Lynx.Except.bindReturned` and `Lynx.Except.bind` do not exist)
  makes the whole stage a no-op, not a failure. `#check` every name once in the LSP
  before guarding, and prefer plain `simp` (no arguments) where the need is generic.
- **Plain `simp` inlines `do let x ← Except.ok v`.** That is the reliable bind pass;
  named bind lemmas are not needed and mostly do not exist.
- **`dsimp only [Def]` is delta + iota.** It unfolds one definition and reduces the
  `match` that unfold exposes (a stuck match on `ofBits []` or on a constructor pair),
  where `simp only [Def]` may leave the match unreduced and `rw` cannot see the arm.
- **Function equalities dodge `Fin` proof-term matching.** A lemma stated with
  `⟨bits.length % 8, …⟩` will not `rw` against a goal's `⟨0, ⋯⟩`. Prove instead
  `f (pack []) = fun _ => …` (`funext`, a `have : ({data := #[]} : ByteArray).size = 0 :=
  by decide`, then `simp [f, pack, hsz]`), `rw` that, and `dsimp` the beta-redex. No
  `Fin` appears in the pattern.
- **`decide` needs a closed term and a `DecidableEq`.** It closes
  `bitSize (pack []) ⟨0, by decide⟩ = 0` and `1 <<< 31 = 2147483648`; it cannot close
  `Term`/`Except` equalities (no instance) — use `rfl` for definitional matches and the
  stated bridges (`Lynx.Term.equal_iff`, `equal_eq_decide`, `compare_self`) otherwise.
- **Take-all is `List.take_of_length_le`, not `List.take_length`** (the latter is
  length-of-take, `min n l.length`). `rw [List.take_of_length_le (by simp
  [integerBits_length])]`.
- **A symbolic `Int` law inverts through `cases`, not through canonical.** `cases part
  with | integer n => …` opens the range with `n : Int`; discharge `requires` with
  `by_cases h1 : -2^31 ≤ n` / `h2 : n ≤ 2^31 - 1`, `rw [if_pos h1, if_neg h2] at
  requires`, `split at requires <;> simp at requires`; the other constructors close with
  `simp [«law:requires/1», Erlang.erlang.«is_integer/1», …] at requires`.
- **Decoding a symbolic `Int` needs the `Nat` cast:** `rw [show (n + 2^31) =
  ↑((n + 2^31).toNat) from (Int.toNat_of_nonneg hnn).symm, decodeInteger_integerBits]`
  (the lemma is `Nat`-valued), then close with `omega` on the modular identity.
- **A dump with no theorem is a snippet-parse failure, not a tactic failure.** Lean
  reports `expected '⟩'` at a misleading position when an edit left an unbalanced `)` or
  a bullet outside the chain; `wc -l` the dump's `_laws.lean` first.
- **Big concrete cascades want `set_option maxRecDepth 10000 in simp [...]`**, and a
  cyclic simp set (`ByteArray.empty` together with the size lemmas) loops: keep
  `ByteArray.empty` out and prove a `have : (…).size = 0 := by decide` instead.

- **`simp` does not normalize lemma-LHS arithmetic.** A lemma stated at depth `(dm + 16) + 14`
  never matches a goal that says `dm + 30`: the terms are equal, not syntactically. Bridge
  first — `rw [show dm + 30 = (dm + 16) + 14 from by omega]` (and the same for the
  `lens_bridge (dm + 18)` form) — then run the big `simp`. Each branch has its own bridge.
- **An eval lemma that takes the compared value as a hypothesis (the `hcmp` form).** State
  `eval/2 … = .ok vres` with `hcmp : compare/3 op vl vr = .ok vres` as an argument and keep
  `compare/3`'s unfolding OUT of the `simp` list: every call site supplies the compare fact
  instead of re-deriving it inside the simp. This is what makes the two-evaluator laws
  assemble from per-shape truth tables.
- **Generalize a canonical lemma over `Term`, not over `String`.** `canon_encT` at
  `(t : Term)` lets the atom callers pass `Term.atom s` directly; a `String` statement forces
  a coercion at every call.
- **The law runner calls the proof with each `Canonical` proof.** The `proof:` block reads
  `exact <Module>.<law>_law t canonical_t canonical_m canonical_ms requires`, so the
  theorem takes `(t : Term) (canonical_t : Canonical t) {m : Term} (canonical_m : Canonical m)
  {ms : Term} (canonical_ms : Canonical ms) (requires : …)` — the terms after the first are
  **implicit**, inferred from their `Canonical` proofs. The postlude also needs
  `public import LensCommon` / `public import Scalar` (with `open Elixir.AshStrangler.Scalar`
  and `open Elixir.AshStrangler.LensRT`), and the law module's `postlude([...])` must list the
  dependency postludes in build order before its own.

## Proving through a text layer (hex, base encodings)

What a hex round trip needed, in the order it was learned. Each is a lemma that was
cheap once the shape was right and an hour when it was not.

- **Iterate on lemmas outside `mix test`.** `LYNX_DEBUG=olean` writes `.olean` files next
  to the translated sources. With `LEAN_PATH=$(lake env printenv LEAN_PATH):<group dir>`
  (run in `deps/lynx/Lean`), `lean scratch.lean` checks a file that `import`s
  `Elixir.Mod` or `Erlang.program` in seconds, against a minute per `mix test` run. Keep
  a scratch file and move it into the postlude when it is clean. A `mix test` run stays
  the final check: the kernel's verdict on a big lemma can differ from the elaborator's.
- **Model a binary as a byte list.** `Lynx.Term.bitstring ⟨bs.toArray⟩ 0 (valid_aligned _)`
  is `bin bs`; `matchInteger_byte`, `matchEnd_byte`, `append_bytes`,
  `binarySegment_aligned` and `integerSegment_byte` are already in Lynx. A function over a
  binary with a known number of symbolic bytes (`[b1, b2, b3, b4]`) then closes by
  `simp [matchInteger_byte, matchInteger_byte_nil, matchTail_bin, bseg, iseg, enc2, …]`;
  no induction. Prove `ofBits (integerBits N (8 * k) false) = bin (bytesOf N k)` once, by
  induction on `k` with `integerBits_add` and `append_bits`, and every 128-bit value
  becomes sixteen bytes.
- **A table the code indexes with `element/2` is a finite check.** State it as a `Bool`
  function and prove `∀ c : Fin 256, chk c.val = true := by decide +kernel`
  (`set_option maxRecDepth 100000 in`); `decide` without `+kernel` runs out of depth, and
  `Term` has no `DecidableEq` here. Then derive the `Nat` form with `split at h`.
- **Match on the cons form the simp normal form uses.** `simp` turns `l ++ r` back into
  `a :: b :: r`, so a lemma stated over `bin (l ++ r)` never fires; state it over
  `bin (a1 :: a2 :: r)`, deriving it from the `++` form with `rfl`.
- **Cut a stdlib helper out of the proof path with a seam.** `Enum.map_join(parts, "-",
  &Base.encode16/1)` became `hex(a) <> "-" <> hex(b) <> …`: identical output, and the
  proof no longer models `map_intersperse` or `iolist_to_binary`. Prefer this to
  proving the helper, and say so in the PR.
- **`conv_lhs` and `ring` are Mathlib.** Use `refine Eq.trans ?_ lemma` then `rw`, and
  `generalize … = P; omega` after `simp only [Nat.add_mul, Nat.mul_comm …]` for a
  nonlinear identity.
- **A `do` chain is `Bind.bind`, not `Except.bind`.** A lemma written with `.bind` does
  not `rw` into a goal printed as `do`. State it as a `do` block with a free
  continuation `f`, prove it by `generalize` on the head term and `cases` on it.
- **Keep `N` a variable through the whole proof.** `subst`ing `N = 2^100 + …` into a
  lemma made the kernel fail after five minutes (see the section above); a wrapper
  `∀ N, N = E → …` proved by `subst; exact`, used with `rw [wrapper … hN]`, did not.
- **A group can load several postludes**: `postlude(["dir_a", "dir_b"])`. Put the heavy
  lemma set in its own directory so a group that does not need it does not export it.
- **`con-leche`/`con-ron` report `fuel exhausted` on any lemma over a few thousand
  kernel steps** (`decode_bits_split_gen`, `encode_N`). It is a bound, not a rejection;
  Lean, the paranoid checker, lean4lean and nanoda accept. Record it in the moduledoc.

## One theorem for a whole family of laws (lists of widths, several parameters)

A law cannot say "for every list of widths": a law parameter is a single term and a `requires:`
over a list needs a recursive predicate. When the claim is about every list of something, prove
the general theorem in a postlude and make each law one instance of it. `ash_strangler`'s
`laws/postlude_widths/Widths.lean` is the worked example: `round_trip_gen` for every non-empty list
of 16, 32 and 64 bit widths summing to at most 94 bits, and six laws that each end in one `exact`.

- **Model the list as Lean data, the Terms as maps of it.** `xs : List (Nat × Nat)` of `(width,
  offset)`, with `wT x := .integer width` and `pT x := .integer (offset - 2^(width-1))`; the
  law's `Lynx.Term.list [...]` is `Lynx.Term.list (xs.map wT)` by `rfl`. Hypotheses are a
  `Fit x` predicate (`width ∈ {16, 32, 64}`, `offset < 2^width`) and `∀ x ∈ xs, Fit x`.
- **Induct on the list for each recursive helper, one lemma each**: `valid_widths?`, `sum_widths`,
  `pack_payload`, the `Enum.any?` predicate (prove `predicate_list/3`, then `any?` by `simp`), and
  `Enum.map_reduce` (prove `-map_reduce/3-lists^mapfoldl/2-/3` by induction on the list, with a
  per-element step lemma, then `map_reduce/3` by `simp [Lynx.Except.guard, is_list_list, hm]`
  where `is_list_list : is_list/1 (Term.list l) = ok true` is a two-line lemma).
- **Keep the bit list abstract.** The packed fields are `packL xs := xs.flatMap fld`; pad it to the
  fixed width with `integerBits 0 k false` and name the whole thing as `integerBits P 94 false`
  for a `P` obtained from `integerBits_decodeInteger`. Everything after that is arithmetic on
  `P`'s three slices; no per-list unfolding survives.
- **`generalize` the list terms before the big `simp`.** `simp` with `List.map_cons` rewrites
  `list (map wT (x :: xs))` into a shape your lemmas no longer match. State the facts (`hv`, `hs`,
  `hp`, `hlW`) first, `generalize Lynx.Term.list (...) = W at *`, then run the unfolding `simp`.
- **`omega` does not see through `2 ^ 62` in a hypothesis**, and with large numerals mixed with `/`
  and `%` it times out or invents counterexamples. State the slice facts over opaque `a b c`
  with their bounds (`facts_N`), prove the arithmetic once there, and instantiate.
- **Several parameters.** A law with k parameters has `:requires/k` and `:ensures/k`, and `and`
  is left associative: `simp only [andAlso_iff, and_assoc] at requires` turns the whole chain into
  one conjunction whichever way it nests; `obtain ⟨a1, b1, c1, a2, ...⟩` then splits it. Three small
  lemmas do the rest (`isint_iff`, `ge_iff`, `le_iff`), and `obtain ⟨n, rfl⟩ := (isint_iff _).mp a1`
  replaces the parameter by `integer n`.
- **The law's proof names the postlude's lemmas in full.** The generated `_laws.lean` does not
  open your namespace: write `Elixir.AshStrangler.UuidV8.W.rt_ens`, not `rt_ens`.
- **Scratch loop for this**: `LYNX_DEBUG=olean`, then a `lean` file importing the group's modules from
  `tmp/<Test>/<group>/` (`LEAN_PATH=$(lake env printenv LEAN_PATH):<that dir>`). A law proof can be
  copied out of the generated `_laws.lean` and run in two seconds. The six laws took one
  `mix test` run between them once the one-parameter instance worked there.

## Nil propagation is not a round trip

When `encode/4` receives a nil part, it returns `nil`, not a UUID string. The law is therefore
`encode(...) == nil`; do not call `decode/4` on the result. Keep this claim separate from
decode-of-encode and state the positions/layouts actually covered in the moduledoc.

- `check_header!/3` runs before the nil scan. Width lists still need a valid non-empty shape
  whose total is at most 94 bits; `[16, 32, 64]` is invalid (112 bits), even if a part is nil.
- The scan is `Enum.any?/2` over a callback. For a nil at the head, `predicate_list/3` stops
  immediately. For later nils, a preceding term must be shown not nil; split on the term's
  constructors and split an atom against `"nil"` where needed.
- In the translated list predicate, the false-initial branch uses `Erlang.erlang.«not/1»`.
  Include it in the simp set; the callback's `==` result alone can leave a residual `not false`.
- The positional laws' other terms are unrestricted, so they also cover multiple nils in those
  layouts. They do not prove nil propagation for every width list.


## Debugging a hosted-runner hang (the laws job that never finished)

The laws job hung on GitHub-hosted runners — every law group, every run, no output after
`Running ExUnit` — while passing locally in minutes. It took three probe rounds and gdb. The
method, in order:

1. **Bound each law file** (`timeout 15m` per file, one file per loop iteration, timestamps
   around it). Round 1's caps firing for all 8 groups proved "every group hangs", not "one group
   is slow" — and kept each run's cost bounded instead of 150 silent minutes.
2. **Probe the runner binary in both modes with a one-line request.** The runner (`lake exe
   Lynx/Lynx.Runner`) has a main serve loop and a `--worker` mode. `echo '{"command":"probe",
   "version":"1.0"}' | ... --worker` answers instantly when healthy and hangs when broken; the
   main mode answered while the worker hung, which split the search space in half. Hold stdin
   open (`( printf ...; sleep 30 ) |`) or the EOF watchdog exits the process before you see
   anything. Read the code first: `serveWorker` vs `serve` differ structurally.
3. **Run a real law in the background and introspect the processes at 2 minutes**: per-process
   State, VmRSS, Threads, wchan, fd list, and **CPU ticks over 10 s** from `/proc/<pid>/stat`
   fields 14+15. Zero ticks with ~850 MB resident = parked, not computing; `wchan=futex_do_wait`
   everywhere = a lock graph, not slowness. `mkdir -p tmp` before backgrounding anything that
   writes into the repo — a fresh checkout has no tmp/, and the redirect failure silently kills
   the background job (round 1's probe bug).
4. **gdb the parked processes** (`sudo apt-get install gdb; gdb -p <pid> -batch -ex 'thread
   apply all bt'`). The stacks named the deadlock precisely: the worker's stdin-watchdog task
   blocked in `stdin.getLine` holding glibc's stdin FILE lock (`_IO_stdfile_0_lock`), while the
   worker's exit path (`_IO_cleanup` → `_IO_flush_all`) waited on that same futex. The worker
   had finished its request and called exit; it never terminated; the runner's
   `readToEnd`+`wait` waited forever.

What it was: `serveWorker`'s stdin-watchdog task (`IO.asTask .dedicated` + blocking `getLine`)
races the response path; hosted runners' thread scheduling consistently let the watcher into
`read` first, and glibc holds the stream lock across a blocking read, so every worker exit
deadlocked on its own flush. Locally the same code always won the race, which is why hundreds of
local runs passed and every hosted run hung. Fix: remove the worker's watchdog (upstream
josevalim/lynx PR); the runner's own `serve` loop keeps one because its main thread loops on
`getLine` and never holds the lock across a response.

Notes for the next one: `strings` on the runner binary shows the IO stack (`libuv`,
`UV_USE_IO_URING`) — worth knowing before blaming io_uring; `LEAN_NUM_THREADS=1/2/4/unset` all
hung, so thread counts were never it; memory was never it (16 GB, 15 available, no OOM); the
Lynx `collect_response` receive has no timeout, so a parked runner holds the ExUnit test until
the outer timeout — expect silence, and make the probe produce the evidence instead.

## The worker deadlock can hit locally too, and the check cache can lie

Two follow-ups to the hang section, both hit while landing the order law:

- **The worker race is a race, not a hosted-only bug.** After an upstream bump the same
  stdin-watchdog deadlock appeared locally: the first law run parked mid-verification with the
  runners idle at 1-2% CPU while the test was still "running". Symptom signature: the runner
  processes exist, near-zero CPU, the ExUnit process waits forever. The local fix is the same
  patch, applied straight into `deps/lynx` (`git apply patches/lynx-worker-no-stdin-watchdog.patch`
  from the programme repo) and recompiling. When a previously-green law file suddenly hangs or
  crawls, check for parked runners before blaming the proof.
- **`_build/laws/lynx/<toolchain>-<hash>/<module-hash>/module.olean` is a content-addressed
  check cache, and a killed run (Ctrl-C, `timeout`, OOM) can leave a partial entry under a key
  that will be hit again.** The symptom is impossible: modules that are green at the pin fail
  their check with `declaration uses sorry`, `decide` stuck at `sorry`, and unsolved goals in
  error-case lemmas that are proven upstream. Wiping `_build/laws/lynx/` is safe (it is a cache)
  and fixed it immediately. Wipe it whenever check failures reference code you know is green.

## A group's postludes must be reachable: list the dependencies, and reach the definitions

Two facts decide whether a postlude can be checked from a clean cache, and a warm local
cache hides both (always run each file with `LYNX_CACHE=0`, one at a time):

- A postlude that `public import`s another postlude directory still needs that directory in
  the group's `postlude([...])` list: a leaf-only list fails cold with `unknown module prefix
  'DecodeBits'` (josevalim/lynx#92). List the whole dependency closure, in any order.
- A postlude is only elaborated against the definitions the group's laws *reach*; it cannot
  mention a translated function no law in the group touches (`unknown identifier
  «split_bits/1»`). So a postlude that talks about the decoder can only be listed in a group
  with a law that reaches the decoder. The order law lives in `round_trip_widths_test.exs`
  for this reason: its own encode-only group could pass only against a warm cache.

When a postlude needs a lemma from another postlude and the two are not in a dependency
relation, copy the lemma (`RoundTrip.lean`'s `hL`/`hL_net` are copies of the decoder's)
instead of adding an import that changes every group's required list.

## Order preservation: proving `</2` on encoded terms

The order law (encoded p1 < encoded p2 for p1 < p2) reduces through four small lemmas, each of
which is reusable:

- `compare_bin_bits` — the term compare on two binaries is `List.compareLex` over their bits
  (`Lynx.Term.compare_step` + `Compare.compareStep`, whose bitstring case is the bit compareLex).
- `compareLex_bits_lt_of_val_lt` — state the bit-layer lemma in the **direction you need only**.
  The biconditional version has a genuinely false branch (compareLex on differing first bits is
  decided by the head alone, so the value-side iff fails); the forward direction is all the term
  bridge needs and its proof is four `simp only` branches and an `omega`.
- `hexSep`/`order_hex` — the hex text (digits + hyphens) orders exactly as the byte values; the
  hyphen positions are equal on both sides, so `compareLex_app_same` strips them.
- `term_lt_of_hex_compareLex` + `byteVal_bytesOf` — `«</2» (bin H1) (bin H2) = .ok true` follows
  from `compareLex H1 H2 = .lt`, which follows from `byteVal (bytesOf N 16) = N % 256^16`
  (`fold_bytesOf`) and `N1 < N2`.

Two glue patterns worth copying:

- **Decoding the requires' raw `</2`.** The order hypothesis is a term-level `«</2»`; the decode
  is the same one-liner as the other W-iffs: `theorem lt_iff_int (a b : Int) :
  «</2» (integer a) (integer b) = .ok true ↔ a < b := by simp [Lynx.Term.true, Lynx.Term.false]`.
- **omega over numeral-expanded powers.** omega treats `2 ^ 100` as an atom, so monotonicity of
  the packing needs the powers expanded: `have h := ...; rw [show ((2:Nat) ^ 100) = 1267...from
  by decide, ...] at h` (get the numerals right — a wrong one fails `decide`, loudly), then
  `omega` closes both the strict order and the `N < 2^128` bounds. Same trick for the
  `m < 256^16` side via `Nat.mod_eq_of_lt`.

## Quantifying a header (estate, tag) over a proven instance

Generalising a proof at constants (estate 0, tag 1) to a range of values was mechanical once
the shape of the guards was known, and the shape is not what the source says:

- Erlang `>=` / `>` translate to `(compare x c).isGE = true` / `compare … = .gt`; `=<` and `<` on
  an integer translate to the plain `Int` `≤` / compare-lt. Read the unsolved goal the checker
  prints (it shows the exact guard) and state each fact in that form; an `Int` fact `1 ≤ ↑t`
  does not match after simp normalises the cast, so the `Nat` form must be given too.
- `omega` is incomplete (no dark/grey shadows). A field read back from a packed integer,
  `(N >>> 112) % 2^16 = e` with `N` a sum of large multiples, can be true and unprovable by it.
  Pin each quotient with `Nat.div_eq_of_lt_le (k := …)` (two linear bounds `omega` does handle),
  then finish the `%` with `omega`.
- Give the check the whole guard in one lemma (`check_header_ok`) and let the law glue
  rewrite with it, rather than unfolding `check_header!/3` in the law.
- A trailing `rfl` after a `simp only` that already closed the goal is "No goals"; drop it.

## Proving through a big evaluator (`Eval.forward/3`: maps, structs, closures)

An evaluator that pattern-matches on Ash structs and runs closures is provable once it
translates, and none of it needed a seam. What the NULL-logic group (nine laws) taught:

- **Reach first, with a throwaway probe.** A trivial concrete law on the root
  (`ensures: root(...) == v`, `proof: sorry`) shows the next cutoff to add; iterate until the
  only error is your own `sorry`. About thirty cutoffs were needed (dates, decimals, casts,
  `String`, `Regex`, `IO`, `System`, exception modules, `Enum.at/slice`); a cut is a claim that
  the path is never taken, so cut only what the law's operands cannot reach, and never cut
  `Map` or `Keyword` when the context or options go through them.
- **Add `@tag timeout: :infinity`** to the law file: a group that reaches this much takes more
  than the default 60 s and fails with a timeout that looks like a proof failure.
- **Map patterns reduce under `simp`**: `Lynx.Term.getMapKeys ks t` is `[]` on a non-map and a
  `find?` on a map's entries, so concrete terms evaluate with `simp [Lynx.Term.getMapKeys]`.
  A **symbolic** term in an `eval` position makes `simp` explore every clause: case-split the
  operand into concrete constructors first (`rcases` on the three truth values, on
  `integer n` / `atom "nil"`), then simp.
- **A struct literal is a map term with its own key order.** A top-level struct built in the
  law is `pure (map [...])` in declaration order, but a struct *nested* in another struct's
  field is a compile-time constant with **sorted** keys. A lemma stated with the wrong order
  does not match syntactically, even though `getMapKeys` does not care. Read the order off the
  translated `*Test.lean` and write the lemma's term in the same order.
- **One dispatcher level per call, unfolded by hand.** `eval/2` consumes a level
  (`Dispatcher.mk _ _ _ (some d)`), and a closure call (`and3`'s right operand,
  `Enum.map`'s function) is a `@[simp]` lemma the translation generates over
  `ofTable T (depth + 1)`. If `simp` unfolds `ofTable` itself it preempts those lemmas. State a
  one-line `rfl` lemma that rewrites only the evaluator's own dispatcher argument
  (`eval (ofTable T (d+1)) = eval (step T (some (ofTable T d)))`) and leave `ofTable` out of the
  simp set. Then the generated closure lemmas fire and the depth you need is the nesting of
  the expression plus one per closure.
- **`forward/3` is `eval/2` on the lens's expression** once `Enum.find_value` over no sources and
  `Keyword.get_lazy` for `now:` are unfolded (`find_value/2`, `find_value/3`,
  `find_value_list/3`, `get_lazy/3`, `context/2`, the `is_function/2`, `keyfind/3` BIFs). Keep
  the dispatcher abstract there; `forward` itself does not consume depth.
- **No `DecidableEq Term` and no Mathlib** in a postlude: state "x is nil or an integer" as
  `(∃ n, x = integer n) ∨ x = atom "nil"` and compare by cases; close propositional goals with
  `refine Classical.byContradiction fun hc => ?_; simp_all`, not `tauto` or `by_contra`.
- **Decompose `requires:` with two lemmas**: `andAlso_true` and `orElse_true`, then one
  per leaf (`tri_of`, `intnil_of`, `isint_of`, `op2_of`, `op4_of`). `a == true or a == false`
  compiles to `isMember a [true, false]`, not two `==`.
- **Prove the group can fail**: break one clause of the evaluator locally (`not3(nil)` to
  `true`) and confirm the run fails, then restore it. This law group's mutation fails in the
  postlude lemma, with `⊢ False`.

## Proving a builder, not just an evaluator (lens round trips)

The round-trip laws for `rename`, `negate`, `affine` and `decode` needed the evaluator group's
tools plus these, none of them obvious:

- **A seam can be the honest answer.** The builders were `defp` and `Lens.of/3` reads the Spark
  DSL, so no law could name them. Make the builders public (`@doc false`) and have `build/3`
  delegate; ask for approval of that production change with the law text. Where a builder
  consults something unreachable (`inspect` for ordering, `Expr.refs/1`), take it as a parameter
  or state the value directly, and say so in the moduledoc.
- **Cut the other combinators' dependencies**: `AshStrangler.Info`, `Sql.Printer`, `Expr`,
  `Ash.Resource.Info`, `Spark`. Translation of a module reaches every function in it, not only
  the one the law calls.
- **Pin each builder's output, then prove over the pinned term.** One postlude lemma per
  builder, `builder (entry literal) = .ok lensTerm`, proves by `simp` in seconds; the evaluator
  lemmas (`forward`/`put` over `lensTerm`) are then cheap. Doing it in one `simp` over the law's
  `ensures:` ran past a quarter of an hour for `decode`. The pin is also the mutation check: a
  changed builder or evaluator clause fails the postlude.
- **A lemma whose left side names a `def` never fires on the goal's literal.** State the lens
  equation with the entry's literal inlined (and in the order the translation prints: a struct
  with variable fields keeps declaration order, a constant one sorts `__spark_metadata__`
  first); the *result* may stay a named `def`, because the evaluator lemmas use it too.
- **Leave `Lynx.Term.getMapKeys` in every simp set.** Without it `simp` unfolds `eval/2` on a
  symbolic operand and runs to `maximum number of steps` (22 minutes of CPU, no message that
  names the cause). Bisect by copying the set that works, not by raising `maxSteps`.
- **Wrap lemmas over `opts` in two literal instances** (`now: 0` alone, and with `prior: P`):
  a lemma that names `optsT` as a `def` does not rewrite the law's expanded keyword list.
- **`≠` is not enough to decide `compare`.** For `l1 != l2` the evaluator's `order` splits on
  `<`/`>`; `rcases Int.lt_or_gt_of_ne h with hlt | hlt` and hand `simp` `hlt`,
  `Int.ne_of_lt hlt`, `(Int.ne_of_lt hlt).symm` and `Int.lt_asymm hlt`.
- **`x == m` admits a float.** `1.0 == 1` is true in Elixir, so a decode domain written with `==`
  contains values the proof cannot treat as integers. Write `===` (it translates to `=:=/2`)
  so the domain is exactly the integers, and read it back with a `seq_of` lemma.
- **`and` mixed with `or` inside a `requires:` becomes `do let a ← A; match a with | false …
  | true => B | other => error`**, not an `andAlso`. Provide `chain2_of` and `chain3_of` and
  decompose with those first. `affine`'s `rem(v - k, m) == 0` is read back as `m ∣ v - k`
  (`Int.dvd_of_tmod_eq_zero`); then `Int.tdiv_mul_cancel` and `Int.mul_tdiv_cancel` close both
  directions of `(x*m + k - k) / m`.
- **Iterate the glue against a compiled postlude.** `lean -R dir -o dir/Post.olean dir/Post.lean`
  with the dump on `LEAN_PATH` rebuilds only the postlude (25 s) and lets a scratch file carry
  the law statements; a full group run is a minute.
- **A background job started with `&` inside a tool call dies at that call's `timeout`.** Pass
  a `timeout` that covers it, or run it in the foreground.

## Semi-invertible lenses (coalesce, collapse): losses stated exactly, and what it cost

- **State a `:semi` loss as a law, not a comment.** For `coalesce` the loss is two single
  inputs (a stored default is written back as `NULL`; a `NULL` attribute reads back as the
  default), so each gets its own law with an exact `ensures:`. For `collapse`, the legacy-side
  direction is a total statement over all nine `true`/`false`/`NULL` pairs of the two flag
  columns. A silent loss that a doc comment names is the thing a later edit removes without
  anyone noticing.
- **Two groups that share lens helpers need a common postlude.** A postlude that names
  `Lens.«rename_lens/1»` only compiles in a group that reaches that function. Put the lens-free
  helpers (`eval_succ`, `arith_*`, `andAlso_true`, `isint_of`, `intnil_of`, `chain3_of`, the
  term builders) in `postlude_lens_common` and list it first in every group that uses them; the
  second use is when to factor, not the first.
- **`#eval` the builder to get the lens term.** In a scratch file that imports the dumped oleans,
  `#eval Lens.«collapse_lens/2» (Dispatcher.ofTable Erlang.program.fun_table 40) entry (Term.map [])`
  prints the exact `Term` to paste as the pinned `def`. `Except.error exhausted` there means a
  cut-off module is on the path (here `Expr.refs/1` for `sources`), not too little fuel.
- **A lifted literal has a generated name; do not write it in the proof.** A large constant struct
  in a law statement becomes `lynx_literal_<hash>`. Pin with
  `theorem col_lens_eq (d) (E : Term) (hE : E = colEntry) : builder D E ctx = .ok colL`, then in
  the law `rw [col_lens_eq k]` and discharge the side goal with `case hE => rfl`.
- **The goal arrives as `Lynx.apply «law:ensures/N» table (k+12) args`.** `simp only [Lynx.apply,
  «law:ensures/N»]` unfolds it; `simp only [«law:ensures/N»]` alone makes no progress.
- **Atoms compare through `atom_to_binary`, and expanding a name into bytes never finishes.**
  `Eval.compare/3` normalises an atom to a binary, so `simp` expanded `"terminated".toUTF8`
  and ran past six minutes of CPU on one write. Prove once, over arbitrary names, `compare (atom
  a) (atom a) = true` and `compare (atom a) (atom b) = false` for `a ≠ b` (use
  `Lynx.Term.binary_compare_eq` and `String.toByteArray_inj`, finish with `split <;> simp`) and
  give `simp` those lemmas in place of `compare/3`, `normalize/1`, `order/2`.
- **A recursive translated function needs its own `succ` lemma.** `Expr.refs/1` unfolds only after
  `collect_refs (ofTable table (d+1)) = collect_refs (step table (some (ofTable table d)))`,
  proved by `rfl`, is in the simp set, as `eval_succ` is for `eval/2`.
- **A job that looks hung is usually computing.** `time timeout N cmd` reports only the child it
  waits for, so a killed `lean` shows 10 s of user time over a 250 s wall time. Look at
  `ps -o pcpu` before concluding a deadlock; `maximum number of steps exceeded` is the real
  signal. To see the goal that simp is stuck on, stage it: one `simp` that unfolds the
  structure without `eval/2`, `trace_state`, then the evaluation.
- **`Int.eq_or_ne` does not exist**; split with `by_cases h : n = d0` and `subst h`.
- **The group's cutoffs differ by what the builder reaches.** `collapse` computes `sources` with
  `Expr.refs/1`, so `lens_semi_test.exs` does not cut `AshStrangler.Expr`, while the `:yes` group
  does. Keep the two cutoff lists in each moduledoc.

## A claim about a rewrite: state both sides through the evaluator, and find the gap with a probe first

(`ash_strangler`'s `Translate` backward rewrite; seven laws, one group.)

- **Probe the claim on a real run before writing law text.** The moduledoc said the rewrite "is taken only when it is exact". A ten-line
  test with one out-of-table row through `Ash.Filter.Runtime` showed it is not: a decode over a column holding a value outside its table
  reads `NULL`, so `!=` and any comparison under `not` select a row the rewrite selects differently. The existing tests only used rows
  inside the table. Existing tests are not evidence for the rows they leave out; probe the rows the claim is about.
- **Cut the pure half out of Ash glue.** `Translate.filter/3` reaches `Ash.Filter.map/2` and `hydrate_refs/2`, which Lynx cannot model.
  `Translate.Backward.plan/2` is the combinator check plus the put of each literal, and reaches only `Eval.put/3`. The Ash walk, literal
  check, `MapSet` wrapping and hydration stay outside, and the moduledoc says they are measured, not proved.
- **A pure seam must not read the clock.** `Eval.put/2` falls back to `DateTime.utc_now/0` through `Keyword.get_lazy`, and a group that
  cuts `DateTime` off cannot reduce past it. Pass `now: nil` when the write expressions never read the clock; that made `plan/2` a
  function of the lens and the literal alone. Land it in the seam PR, before the laws.
- **State "the same value" as `exists r, original = ok r and rewritten = ok r`,** not as `original = rewritten`. The second holds when
  both sides are errors, and the law's `==/2` then fails. Prove the stronger form once and let the law glue consume it.
- **Prove the comparison primitive once, and leave it out of the unfolding set.** Unfolding `Eval.compare/3` makes `order/2` split on
  `n < m`, and a decode forward then took minutes. `compare(==, integer a, integer b) = ok (atom (if a = b ...))`, the same for `!=`,
  and `compare(_, nil, _) = nil` as three small lemmas make each forward lemma a few seconds. Booleans (atoms) need their own two facts
  about `Term.compare` on `"false"`/`"true"`, which `decide` proves.
- **A simp lemma with an unused explicit argument is silently unusable.** `theorem cmp_ii_eq (d : Nat) (a b : Int)` where `d` is not in
  the statement never fires, and with the definitions removed from the simp set the goal sits there for minutes. Take the argument out.
- **`simp` normalises a literal list in the goal before it tries your lemma.** A lemma about `plan _ lens (list [integer a, integer b])`
  did not fire under `simp [lemma]`, and did under `simp only [lemma]` run first, or with the arguments given explicitly. Stage it:
  unfold, `simp only [plan_lemma a b]`, then the full simp.
- **A bound lens is not a lens term.** After `simp only [bind, Except.bind, pure, Except.pure]` the constructor call is a scrutinee; a
  `simp only [ctor_eq, bind, ...]` in one step did not rewrite it, and `rw [ctor_eq ...]` after the reduction did. A constructor
  equation stated at `(d + 12)` needs a copy stated at the depth the law runs at, proved by `simpa using ctor_eq (d + 2)`.
- **Introduce the case split before the hypotheses that mention the variable.** `by_cases a = m1` then `simp [h]` rewrote `a` in the goal
  and not in the earlier `o1 : orig ... a = ...`; `simp_all` rewrites both.
- **Assembling a postlude from scratch files: grep for a second `namespace`.** A body copied from a file that opened its own namespace
  nested the names (`X.X.lemma`), every `import` of it saw no lemma, and the error was "unknown identifier" only at the use.
- **A mutation inside a pinned module fails in the postlude, not in the law.** The lemmas state the translated term, so changing a decode
  reverse table, adding `:affine` to the exact set, or removing the `nil` clause each failed the group at the lemma that states it. Record
  that, as the S2 group's moduledoc does; do not hunt for a mutation that reaches the law glue.
- **Cost.** The group is about four minutes cold (postlude 55 s, law proofs the rest); the whole suite was 661 s. Compile lemma chains to
  oleans in scratch (`lean X.lean -o /tmp/tbo/X.olean`, with that directory on `LEAN_PATH`) so an experiment is seconds, and put a
  `timeout` on every Lean call: one runaway `simp` at depth `d + 40` ran six minutes before its step limit. Depth `d + 14` was enough.
- **A group can reach the definitions it imports only through a call.** Importing `LensRoundTrip` needed `Lens.classify/1` translated, so the
  three constructor laws state `Lens.classify(lens) == ...` in `ensures:`. That also ties each to the `:yes` claim, as the S2 laws do.

### Fixing what the laws found (the same group, second round)

- **Restrict the rewrite instead of weakening the law, and prove the restriction's premise.** The claim "the rewrite selects the same rows"
  held for `==` and `in` and failed for `!=` and under `not`. The fix was to take the rewrite only where a row is selected by being `true`
  (reached from the root through `and`/`or`), and the new law says why that is sound: replacing an operand by one that is `true` exactly when
  it was leaves `and` and `or` `true` exactly when they were. `not` has no such law, and the moduledoc says that is the reason the walk stops.
- **A `requires:` that names a property of the input is a claim the code must enforce.** `m1 != m2` was in every decode law, and nothing in the
  DSL checked it: a table sending two legacy values to one modern value was built with `invertible: :yes` and the rewrite missed rows. Probe
  each such precondition against the real constructor before relying on it, and give the refusal its own law.
- **The seam and the laws of a changed seam land together.** The seam PR is separate when it preserves behaviour. A fix that changes what the
  seam answers breaks the existing law group's compile in CI, so the fix, its regression tests and the law update are one PR; keep the
  commits separate inside it.
- **`rfl` evaluates a translated term, and it is fast.** A truth table over `true`/`false`/`NULL` through `Eval.forward/3`, and a refusal that
  does not depend on a symbolic integer, closed by `rcases … <;> rfl` in seconds; the same goals with the evaluator in a `simp` set ran 20
  minutes to the step limit. Try `rfl` first. It fails where the term compares two symbolic integers (`m == m`): those need the comparison
  lemma and `simp`.
- **A scratch loop of seconds.** The runner leaves the generated `.lean` tree in `tmp/<Module>/<group>/` until the next run; copy it, compile
  every file in dependency order with `lean -o X.olean X.lean` (`LEAN_PATH` with that directory, about 50 s for the whole tree), then compile
  only the lemmas under work, with the slow already-proved ones stated and `sorry`'d. A plain `lean` run of an unchanged slow lemma exceeded
  the step limit that the runner passes, so use the scratch loop for the lemmas you are changing and let the runner check the real file.

## A claim about a checker: a verdict as data, and what a second group may share

A checker (here `Obligations`, which decides a table's totality and injectivity) is provable
once its decision is data and its message text is not. Lynx cannot reach `inspect`, heredocs or
`Enum.group_by` (it compiles to a call into `:Dict`), so:

- Put the decision in a public pure function over plain data (`decode_verdict(pairs, legacy_domain,
  modern_domain)` returns `%{get_total: :ok | :unbounded | {:missing, xs}, ...}`), and render the
  finding from the verdict. Existing tests of the findings are the acceptance test for the seam.
  Replace `Enum.group_by` with a short recursion; keep the order a message depended on in the
  renderer (`Enum.sort_by`), not in the verdict.
- A seam found a bug here: `legacy -- keys` reports a domain value listed twice as missing. A
  law of the form "ok exactly when every value is a key" finds that at once; the law text for a
  checker should say what happens to a repeated value.
- State a law for what the checker computes on the table shape (two keys, two-value domains),
  not for `accepted` in general: an `iff` over the four membership cases, plus one capstone that
  feeds "no errors" into an earlier group's hypotheses (`m1 != m2`, the domain) and so discharges
  them instead of assuming them.

**A second group may share a postlude only if every function the postlude names is reachable
from that group.** `LensRoundTrip.lean` named `rename_lens`, `negate_lens`, `not_expr` in the
simp list of its decode lemmas, so a group that only builds a decode lens failed with
`Unknown identifier` for names it never calls. The fix is the 0/1/N rule applied to a postlude:
move the decode lemmas into their own file (`LensDecode.lean`), trim the simp lists to what a
decode lens reaches, and list it first. Both users re-run (S2, S5 and the new group).

Proof patterns that were new:

- A closure lemma at `ofTable table (d + 13)` is stated for any depth `d`, yet `simp [lemma]` may
  not rewrite the call in a larger goal. `rw [lemma, lemma]` does; then `by_cases` and `simp`.
- `Lynx.Term` has no `DecidableEq`. State a result as `if x = a ∨ x = b then … else …` over `Int`
  props, and a predicate as a `Bool` built from `decide` (`errB`), not as a `Prop` with `match`.
- A hypothesis `hc : m1 = m2` rewrites the other case hypotheses into a different shape
  (`u = m1 ∨ u = m1` becomes `u = m1`). `subst hc` first and split on the normalised atoms in that
  branch; split on the `∨` forms in the other.
- `rcases h with rfl | rfl` on `d1 = l1` eliminates `l1`, the table key, not `d1`. Use
  `rcases … with h | h <;> subst d1`.
- `compare (fuel (atom s) b) (atom s) b = eq ↔ b = atom s` (atom on the left) is not in Lynx; it is
  four lines and closes every `atom` against `tuple` comparison.
- A requires that calls other functions (`not Obligations.decode_errors?(…)`) becomes
  `∃ bound, ∀ depth ≥ bound, apply … = ok true`. `obtain ⟨b, hb⟩ := requires`, take `hb (b + 14)`,
  rewrite the verdict with the postlude lemma at depth `b`, then pick the proof depth as
  `d + 2 + 12` so that the older lemmas at `d' + 12` apply at `d' := d + 2`.

The scratch loop that made this cheap: copy `tmp/<Module>/<group>` to a scratch directory, build
its `.olean`s once with `lean -o` in dependency order, then compile one `Q.lean` that imports the
postlude and states one lemma (1–5 seconds a probe; a group run is 1–4 minutes). Move the lemma into
the postlude only when it closes.

## A claim for a list of any length: encode it as a Lean list, and let the arguments' canonical form do the equality

A law about a two-entry table is a finite case split; a law about a table of any length is an
induction, and it turned out cheaper than the two-entry one (the group ran in 47 s, the proof
was about 700 lines of Lean with no tactic over a dozen lines).

- **Every law argument arrives with `Lynx.Term.Canonical`.** `Term.eq_of_canonical` then makes
  `:erlang.=:=` structural equality on *any* value (integers, atoms, text, floats, nested
  terms), and `Term.compareExact_self` gives reflexivity. So a law that only moves values
  around and compares them with `===` needs no `is_integer` guard and no kind: state it for
  any term, and keep `Canonical (T xs) → ∀ x ∈ xs, Canonical x` (induction, `cases` on the
  `cons`) in the postlude. Floats are in scope too: `1 === 1.0` is false in the model, as in
  OTP.
- **The depth bound does not grow with the list.** A recursion over the list passes the
  dispatcher through unchanged (`reject_list`, `filter_list`, `-map/2-lists^map/1-/2`), and a
  closure applied per element is applied at the same depth every time. So the bound is a
  constant (`d + 14` for `Enum.reject` with an `in` closure), the lemma is a plain
  induction on the Lean list, and the law's `exact ⟨14, fun depth hd => …⟩` is unchanged.
  Prove each function's behaviour on `Term.list xs` once (`reject_list`, `filter_list`,
  `map`, the user's own recursions) and compose.
- **Encode, then state the closure's value for any element.** `abbrev T := Term.list` and
  `encP ps := T (ps.map fun p => Term.tuple #[p.1, p.2])`; a closure lemma is stated for one
  element (`-covered/2-fun-0-/2 … x = ok (boolT (decide (x ∈ vals)))`, proved through
  `member/2_list` and `eq_of_canonical`), and the list lemma is an induction on `dom` that
  rewrites with it. The reject lemma's goal after one unfolding is a `match` on
  `if boolT … = atom "false" then …`: `by_cases hx : x ∈ vals` and
  `simp [hx, boolT, Term.true, Term.false, ih]` closes it.
- **An accumulating recursion needs the accumulator generalised, and a model that is not the
  implementation.** `group_by_modern(rest, groups)` folds a table into groups; the invariant
  is `grpL xs (seenG P) = seenG (P ++ xs)`, where `seenG P` is the groups of the prefix
  written as `(firsts mods).map (fun m => (m, legacies P m))`. The step lemma
  (`addL (seenG P) m l = seenG (P ++ [(l, m)])`) needs `firsts` to be nodup and its members to
  be exactly the unseen elements (`firstsL_spec`), and `firstsL (A ++ [m]) seen` (snoc).
  State the law's own helpers (`firsts`, `legacies`, `groups_for`) as different recursions from
  the code under proof: the proof is then the bridge between two algorithms, not a restatement.
- **A property over two forms is a Lean statement about counts, not a new tactic.** "The
  modern values are distinct" against "every group is a singleton" is `Nodup (mods P) ↔ ∀ m,
  (legs P m).length ≤ 1`, by induction with `omega` closing the arithmetic: core has no
  `nodup_iff_count_le_one`, so prove the direction you need on the spot.
- **`simp` cannot decide `match T l with | atom "nil" => …`**: `T l` is not a constructor.
  `rcases l with _ | ⟨x, xs⟩` first, or `generalize hg : uncL _ vals = g at hu` and
  `rcases g` (keeping the filter folded: letting `simp` unfold `uncL` or `List.filter` turns
  the goal into `∃ x, x ∈ xs ∧ …`, which nothing closes). Do the case split on the value you
  are going to compare, not on the list.
- **A recorded `simp` set can unfold the very lemma you need.** In a goal with `verdictT ps dl
  dm` (a definition standing for the verdict map), `simp [verdictT, …, derr_gen]` unfolds
  `verdictT` before `derr_gen` can match: run `simp only [ensures, Lynx.apply, hv, derr_gen,
  bind, Except.bind, pure, Except.pure]` first and unfold the definition in a second `simp`.
- **A group that does not translate `Eval` cannot list `postlude_lens_common`**: `LensCommon`
  imports `Elixir.AshStrangler.Eval`, and the run fails with "import 'LensCommon' must precede
  this file and verify successfully". Put the few lemmas it needs (`andAlso_true` with the
  `badbool` flag as a parameter, a `pairs_of`-style decoder of `requires`) in the group's own
  postlude. The law module's helpers are importable from the postlude
  (`public import Elixir.AshStrangler.Laws.<Module>`), and a law's `proof:` can be one line,
  `exact Mod.my_law pairs canonical_pairs requires`, with the theorem in the postlude stated with the
  generated `«law:ensures/n»` names: iterate on it with the scratch loop instead of the run.
- **`if_true`/`if_false` are deprecated warnings, and a postlude warning is fatal**: write
  `ite_true`/`ite_false`.
- **`mix deps.get` replaces `deps/lynx` and drops the runner patch** (see the worker
  deadlock section): re-apply `patches/lynx-worker-no-stdin-watchdog.patch` and
  `mix deps.compile lynx --force`, or every run hangs without output.

## The working environment does not survive a reboot

`/tmp/proof-work` (worktrees, `deps/`, `_build/`, the `tmp/` olean dumps) is gone after a
reboot; only committed work in the repository's object store survives, so commit WIP in the
worktree early. Rebuilding: `git worktree prune`, `git worktree add`, `docker start`
the beam/postgres containers, then `mix deps.get`, apply the runner patch and
`mix deps.compile` (about 7 minutes cold). Two traps: a worktree's `.git` points at a host
path, so `git apply` **inside the container** fails (apply on the host); and
`docker exec bash -lc` resets `PATH`, losing `lake` (use `bash -c` with `PATH=/elan/bin:$PATH`).
A long container job must be started with `docker exec -d … > log` or it dies with the tool call.

- **The scratch tree can be lost mid-project, not only at a reboot.** A wipe of `/tmp` took an
  uncommitted law module and a 2,400-line scratch proof after ~90 verified compiles. Commit
  every verified compile as a checkpoint (`scratch/Tdp-cNN.lean`, one per `DONE rc=0`) and push
  it; keep `/tmp` snapshots too (`/tmp/s15/snap/Tdp-cNN.lean`). Rebuild from commit history
  when the scratch is gone, and delete `scratch/` before the laws PR. Never commit a checkpoint
  that still has a `sorry`: revert to the last clean one instead.

A token without the `workflow` scope cannot push a change to `.github/workflows/*`: the push
is rejected as a whole, so keep workflow edits out of a law branch and hand them over as a diff.

### A law over any value, not only integers

Widening a law from `is_integer(x) or x == nil` to every value is mostly a question of
which values the code never looks inside, and then one lemma per place it does.

- **An operand that is evaluated is not "any term".** A struct in an expression position is
  an evaluator node. State the exclusion in `requires:` as
  `not (is_map(x) and is_map_key(x, :__struct__))` and prove once that such a value is its
  own result (`eval_lit`): a map without a `__struct__` key makes every struct pattern's
  `getMapKeys` return `[]`, so the clauses fall through to the literal clause. Ten lines,
  and every law about operands reuses it.
- **Excluding only the structs the code treats specially** (`%Ash.NotLoaded{}`,
  `%Ash.ForbiddenField{}`): write `not (is_struct(x, A) or is_struct(x, B))`. Define the
  Lean predicate in the code's own terms, `getMapKeys [atom "__struct__"] x ≠ [atom "A"] ∧ …`,
  not as a constructor case split: `simp` then closes the code's `match` using the
  hypotheses in context, and the 12-constructor `cases` never runs.
- **Generalising a literal to a variable can wake a clause the literal skipped.** `==` with
  the literal `nil` answers `IS NULL` through its own clause, so a law about "a NULL operand
  gives NULL" needs `x != nil` once `x` is any value. Read every clause head of the function,
  not only the one the integer case took.
- **`==` in an `ensures:` equates `1` and `1.0`.** For a law over any value compare with
  `===`; the simp lemma `«=:=/2_self»` closes it.
- **When the code normalises before comparing** (an atom compares as the string it names),
  state the law with a local `defp norm/1` copy and prove `norm = normalize` per constructor
  (`first | rfl | simp`). Prove the comparison as `==` on the normalised values, through the
  ordering function on values that are not maps, and the law's `norm(x) == norm(v)`
  rewrites to it. Integers, atoms and binaries are the whole scalar domain this covers; a
  float needs the ordering clauses for `1 == 1.0`.
- **`requires:` shapes differ** with the connective: `A and B` is `Lynx.Except.andAlso`,
  three operands is a `do`/`match`, a `not (… and …)` is a `match` on the inner result, and
  an `is_struct/2` is a `getMapKeys` guard cascade. Copy the shape from the generated
  `…:requires/N` into one readback lemma per shape.

Two scratch-loop traps:

- The pipeline prepends `import Lynx.Runner.Elab` to every postlude. A scratch copy compiled
  without it burns the simp step budget (about three minutes, then "maximum number of steps
  exceeded") on lemmas that take seconds in the pipeline. The failure looks like a broken
  lemma and is not.
- `open Classical` for a whole file makes the same simp calls exceed their steps. Use
  `open Classical in` on the one theorem whose statement has an `if x = t`.

### Lemmas two groups need: a shared postlude, and eval-level lemmas

- A lemma about the evaluator (not about a group's law module) belongs in its own postlude,
  `postlude_scalar/Scalar.lean`, imported by each group's `postlude([...])` before the files
  that use it. Two copies drift: the integer-only version and the any-value version of the
  same fact sat side by side until the shared file replaced them. A lemma that names the
  group's law module (`…Laws.XTest.«known?/1»`) stays in that group's postlude.
- A shared file may import `Erlang.program`: each group compiles its own copy, so
  `ofTable fun_table` there is that group's table.
- To prove a lens `put` or `forward` generic in a value, do not run the big per-group `simp`
  macro over every constructor of the value: 54 cases took five minutes and timed out. Prove
  `forward = eval` once (`ren_fwd_eval`), then `eval` of the call node from the evaluations of
  its operands (`eval_cmp`, `eval_in_core`), then the operands (`ref_eval`, `eval_lit`). Each
  lemma is a 10 s `simp` with the hypotheses as arguments, and the laws compose them. Take
  `compare/3` out of the simp set and pass its result as a hypothesis (`hc`), or the macro
  unfolds it into a `match` on a variable.
- Cap scratch compiles with `timeout`. A generic simp that diverges does not fail, it burns
  the cap: three experiments cost 15, 5 and 4 minutes before the cap was set to 100 s.
- A law over text found a loss the integer law could not state: `NULLIF` compares as the
  evaluator does, so `:a` and `"a"` are one value to it. The `requires:` says so
  (`v === d or apart?(v, d)`); state a loss like this, do not narrow the domain until it
  disappears.

### A lens over a list of any length: the closure search is the induction

`decode` over a table of any length (`lens_decode_general_test.exs`, 58 s cold, 700 lines of
postlude) went through four lemmas, each a 10 s `simp`.

- **Name the closure and prove its one step first.** `Enum.find_value(pairs, no_match, fn …)`
  is `find_value_list/3` applied to `Term.function false "Mod" "-eval/2-fun-7-" 1 #[ctx, subj]`.
  State what that function returns for one pair (`case_fun`: from `eval_lit` and the
  comparison's result as a hypothesis), then prove the whole list by induction with
  `simp [find_value_list/3, Dispatcher.step, Dispatcher.lookup, Dispatcher.find, <the one step>]`.
  The list recursion stays on one dispatcher; only applying the closure takes a level, so the
  list lemma holds at `d + 2` with the closure body at `d + 1` for any length.
- **Unfolding `eval` once moves the nested calls down a level.** After
  `rw [show d + 3 = (d + 2) + 1 from rfl, eval_succ]` the subject evaluation, the list search
  and the result's evaluation are all at `d + 2`. State their hypotheses there, not at `d + 3`:
  at the outer level the goal has the right shape and a simp lemma that never matches.
- **Give the search a spec** (`hit x ps`, the first pair with key `x`) and let the evaluator
  lemma return it. Everything about the table (distinct keys, kinds, membership) is then plain
  list reasoning about `hit`, without the evaluator.
- **Equality inside one kind** is `compare_integers`, `compare_eq_atom`, `binary_compare_eq`
  and `String.toByteArray_inj` (atoms normalise to their names' bytes, except `true` and
  `false`). Mixed kinds are not equal-iff-identical (`:a` is `"a"` to `compare/3`): put the
  kind in the `requires:` rather than the proof.
- Lean here has no Mathlib: `by_contra` is unknown, `exact?` works.
- **A group cannot use another group's proof** (josevalim/lynx#92). When the new law's
  hypotheses are what another group proves a checker computes, restate them with the same
  helpers and name the unjoined link under "Not proven".

### A chain of nested nodes, and the builder that makes it

`if` chains of any length (`eval_chain_test.exs`) and `collapse_forward/1` over any state list
(`lens_collapse_general_test.exs`) are the same shape: a list becomes a nest.

- **One `eval` level per nesting.** `rw [show d + (n+1) + 4 = (d + n + 4) + 1 from rfl, eval_succ_s]`
  unfolds the outer `if`, and its guard, its branch and the chain of the rest are then at
  `d + n + 4`. Write the fuel as `d + n + c` (`d` first): `d + (n+1) + c` and `(d + n + c) + 1` are
  then equal by `rfl`, and `n + 1 + c + d` is not.
- **Take a guard's value as a hypothesis.** The chain lemma wants `∀ e, eval (ofTable (e + 3)) g ctx
  = ok (atom s)` and a truth value `s`; a literal, `is_nil(x)` and `not is_nil(x)` each prove that
  separately, so the chain lemma never learns what a guard is. Put it in its own postlude
  (`postlude_chain_core`) when a second group needs it: a postlude that imports its group's law
  module cannot be shared.
- **A builder's key order is not the law's.** `Lens.call/3` builds the node as `name, args,
  operator?, relationship_path`; a `%Ash.Query.Call{}` literal in a law module comes out as
  `operator?, relationship_path, name, args`. `eval` reads a node by key, so the two evaluate alike
  (`eval_perm`, one `simp`), but the terms differ and a lemma stated for one does not rewrite the
  other. Prove the swap once, then the chain lemma again in the builder's order.
- **A builder over a list is four small inductions**: `flat_map_list/2` (a closure returning `[]`
  or `[x]` is a `simp`), `find_value_list/3`, `reverse/1` (`lists:reverse/2_lists` after the
  three-element split) and `-reduce/3-lists^foldl/2-/3` (generalise the accumulator). `List.foldl`
  of a reversed list is the nest: `l.reverse.foldl f d = chain l d`.
- **A stdlib quirk the spec must say.** `Enum.find_value/2` skips `nil` and `false`, so the
  builder's `:otherwise` fallback is the first such state whose value is neither; a spec that
  takes the first `:otherwise` state's value is wrong for a `false` value. Found by stating the
  fallback as `fb` and failing to prove the obvious one.
- **A private builder is a seam.** `collapse_forward/1` was `defp`; a law over it needs it public
  (`@doc false`), as its own behaviour-preserving PR. Running the whole constructor
  (`collapse_lens/2`: `uniq`, `any?`, `Expr.refs`, the writes) to reach one field costs a proof per
  helper, and the field assignment is one line a reader checks.

### A fold into a map: group a list's items by key (`estate_writers_test.exs`)

`Estate.Report.writers_by_column/1` turns `{relation, column, resource}` triples into
`%{{relation, column} => [resource]}`. The group is 24 s cold, the postlude 520 lines, and the
whole thing was an invariant and four small lemmas.

- **`Enum.group_by/3` does not translate.** Its clauses reach a deprecated `Dict` module and the
  translation stops at `unknown module :Dict`. Write the fold yourself, `Enum.reduce/3` over
  `Map.update(acc, key, [item], &add(&1, item))`, as its own behaviour-preserving PR; `Map.update/4`,
  `Enum.reduce/3`, `in` on a list and `++` all translate.
- **Compare with `===` and never look inside a value.** A map's keys, `Enum.member?/2` on a list
  and `:lists.member/2` are exact equality, `Term.compareExact … = .eq`. A law written with `==` is
  about a different relation (`1 == 1.0`). With `Ex a b := compareExact (fuel a b) a b = .eq` and
  `compareExact_self`, `_eq_symm` and `_eq_trans`, `Ex` is an equivalence and the proof never meets
  a relation's, column's or resource's actual shape: the law ranges over any terms, and its
  `requires:` only says the list is a list of triples.
- **The invariant is the map's lookup.** `Inv done es := ∀ k, mapLookup es k = wrap (F (wf done k))`,
  where `wf done k` collects the items whose key is `Ex` to `k` and `wrap [] = none`. One step
  case-splits on `mapLookup es key` (present: `Map.update/4` takes the `update_of_getMapKeys` branch
  and `mapPut`s the new list; absent: `maps:put`), then `mapLookup_mapPut` gives the new lookup at
  every `k`: the key's value if `Ex k key`, else the old one. `getMapKeys [key] (.map es)` is
  `match mapLookup es key with some v => [v] | none => []`, once; every translated `match` on
  `%{^key => v}` goes through it.
- **Prove the stored list against a one-step spec, then against the oracle.** The code keeps each
  item once by `if item in acc, do: acc, else: acc ++ [item]`; the oracle walks with a
  `seen` list (`first_seen(items, seen)`). `foldl addW acc ws = acc ++ nubSeen seen ws` for acc
  and seen with the same members is one induction, and the oracle is structural (`Enum.reject`
  would make it non-structural and cost a depth level per call, which a quantified length cannot
  pay).
- **A fold over a list term is `fold_list` over `Term.list (items.map enc)`.** `induction r
  generalizing done es` with `Inv done es → ∃ es', fold … = ok (map es') ∧ Inv (done ++ r) es'`;
  inside, `simp [«-reduce/3-lists^foldl/2-/3», Dispatcher.step, Dispatcher.lookup, Dispatcher.find,
  <the closure's one-step lemma>]`. The closure's `Map.update/4` call takes a level of its own for the
  update function, so the fold is at `d + 2` and the closure body at `d + 1`.
- **Depth binder: choose the bound so the depth is `d + k` for exactly the `k` the lemmas use.**
  `find_gen2 d` states the dispatcher as `ofTable table (d + 1)`; a goal at `d + 4` does not match
  it (a discrimination tree sees `4` against `1`). Open the law with `refine ⟨1, …⟩` and
  `depth = d + 1` when the code needs only one level.
- **A struct literal in a law is the whole struct.** `%Legacy{write_rules: rules}` becomes a map
  with every field at its default, and a `match` on `%Legacy{write_rules: r}` is a `getMapKeys`
  of two keys; `simp [Lynx.Term.getMapKeys, Term.mapLookup]` evaluates it on the literal once
  `Enum.find/2` has been replaced by its result.
- **A pure closure that raises on bad input is a `requires:`.** `Keyword.keys/1` throws on a
  non-atom key; the law's `requires: keyword?(kw)` names exactly that and the cutoffs for its
  error path (`inspect`, `String.Chars`, `ArgumentError`) are then unreachable.
- **The scratch loop.** `LYNX_DEBUG=olean LYNX_CACHE=0 MIX_ENV=laws mix test laws/<file>` leaves
  oleans; copy the dump to a fresh directory and compile scratch files against it
  (`LEAN_PATH=$(lake env printenv LEAN_PATH):<copy>`): 2 s per attempt against 25 s for a mix run.

## Round trips over a list of any length (what the collapse write/read laws cost)

- **Put the seam in the code, not the proof.** A proof over a list needs a lemma per
  standard-library function the code calls (`Enum.flat_map`, `uniq`, `split_with`,
  `Keyword.keys`). Rewriting those as plain recursion with the same results (a separate,
  behaviour-preserving PR before the laws) removes the lemmas, and a closure's
  `-fun-N-` name in the translation changes with it: update every postlude that lists
  closure names.
- **Prove an equality between the translated function and a Lean-side list function by
  induction on the compact state list** (`List (Term × Term × List (Term × Term))` with a
  well-formedness predicate), then rewrite once at the top. A `generalize encC cs = A at …`
  keeps `simp only [encC]` from unfolding the whole-list argument that stays fixed in an
  induction over a sublist; `subst` it back at the end.
- **A recursive evaluator lemma is an `Ev` bound, not an equation.** State `Ev e ctx r K :=
  ∀ n ≥ K, eval (DT n) e ctx = ok r`; composite nodes take `max` of their children's
  bounds plus a constant, and every node lemma is stated for all larger depths.
- **`Eval`'s call clauses are one big matcher.** Resolve it with `simp`, then
  `iterate 4 (split; all_goals first | (exfalso; simp_all; done) | skip)`, then finish.
- **Nested `do` after `match`**: `split` and `exfalso; simp_all` resolve it; `by_contra` is not
  available, use `Classical.byContradiction`.
- **`Term.list [..]` arguments get stuck in matchers.** Use `Term.cons` (or `T l` with
  `Term.list_cons`) and `abbrev` the encoder so `simp` sees one form.
- **`==` is loose, `===` is exact.** A law that needs "these two atom lists are equal" is
  provable with `===` (`ceq` + `eq_of_canonical`); with `==` it needs a lemma per term shape.
  If the spec is yours, state it with `===`.
- **Depth bookkeeping.** `DT (d + 6 + 1)` and `DT (d + 7)` are defeq but not syntactically equal:
  `rw [show d + 5 + 2 = d + 6 + 1 from rfl] at h` before `simp [h]`, and normalise `T`/`optsN`
  in the hypotheses (`simp only [T, optsN] at h…`) so they match the unfolded goal.
- **Mutation-check the postlude, not just the law.** Flip one fallback, drop one dedup,
  swap one branch in the code, and one rule in the spec; each must fail at a named lemma,
  not at a late `simp`.

## A claim over a tree of Ash structs (what the refusal laws cost)

- **A recursion over a struct tree needs a termination suffix.** Lean cannot see an `%Call{args: args}`
  shrinking, so the translation fails with "failed to prove termination". Add
  `termination_suffix(&Mod.refusal/1, ~LEAN"partial_fixpoint", recur: true)` to the group (`recur` covers
  the helper it calls in a cycle); a call it cannot finish raises, and the proof is about the calls that
  return. A function that calls a function value (`Expr.map/2` with a closure) is bounded by the call
  depth instead, and a proof there is "from some depth on".
- **Unfold a partial fixpoint with `rw [f.eq_def]`.** On a built term (`callT n args f`, a `def`) the
  per-pattern equation theorems do not match; `eq_def` does, and `simp [callT, Lynx.Term.getMapKeys,
  Lynx.Term.equalExact_eq_decide]` then resolves each struct clause. An `abbrev` for the function blocks
  the `rw` pattern: write its full name.
- **State the tree as an inductive predicate over Terms, not as a Lean datatype.** `Tr : Term → Prop` with
  `TrL` for argument lists and `PL` for pairs, derived once from the law's `tree?/1` by induction on
  `sizeOf`, is enough; the lemmas are relations between two translated functions (`refusal t = ok r` and
  `Translate.refusal b = ok g` with `Rel r g`), proved by a `mutual theorem` that matches on the
  derivation. No `enc`/`bld` functions to keep in step with the law module.
- **`Dispatcher.ofTable` is not to be unfolded.** The program file has a `@[simp]` `.pure` lemma for every
  function value (`Translate:ash_node/1.pure`); `simp [DT]` applies it. To match
  `Dispatcher.mk _ _ _ (some d)` in a depth-bounded function, `have DT_succ : DT (m+1) = step table (some
  (DT m)) := rfl` and `rw` it at the goal only.
- **Put the message out of the proof's path.** A `"#{x}"` or `inspect/1` in a reason string reaches a cut
  function, and a success proof must show a cut unreachable. `Atom.to_string(n) <> "..."` and `<>` of
  literals translate to bit-string segments both sides compute the same way, so the message needs only
  `bitSize b 0 % 8 = 0` for the one binary it takes.
- **A law over a whole domain finds its edge.** The sort law was false for the literal `nil` forward
  expression (`fetch_lens/2` calls it no forward lens); the proof stopped at `bt ≠ atom "nil"`. Exclude
  it in `requires` and say so in the moduledoc.
- **Mutation-check the order too.** Swapping `refusal(left) || refusal(right)` is rejected at the lemma
  about the boolean node, not at a late `simp`.

### Proving a walk over Ash structs with hooks (the filter-walk laws)

- **The whole module is translated, not the functions the law names.** Every recursive function in the
  module under proof needs its `termination_suffix`, including one the law never calls (`literal?/1`
  over a `MapSet`); one missing suffix fails the translation, not a proof.
- **Pass the Ash calls in, and pass closures as captures of the law module's private functions.**
  `filter_with(lenses, filter, &hydrate/1, &accept/3)` translates to `Term.function false <Law> "hydrate" 1
  #[]`; an `abbrev` of that term plus `Dispatcher.pure (DT (m+1)) F #[x] = f x := by simp [DT]` is the
  whole dispatch story. Fix one depth (`DT (m+3)`) in every theorem and the bound is the constant 3.
- **Build the lens table with the law's own `build/1`, not a struct literal.** `Term.map` is an ordered
  list: a `%Ref{attribute: a}` literal compiles to sorted keys, `build/1`'s struct to defaults first. The
  two are `=:=` in Erlang and different Terms in Lean.
- **A stand-in for a hook must not look like what the code destructures.** A hydration that returned
  `{:hydrated, e}` was read by the spec's own `{k, v}` clause as a keyword pair; a three-element tuple
  fixed it. The same trap sits in any checker the law runs over the walk's output.
- **One induction, a `Good` relation, and the three-way split per node.** `Good spec R` says the code's
  answer `R` is the spec's answer built (ok), or the spec's refusal with its node built (error). Per
  node, one lemma for the ok case and one per operand for the error case (`sb_bool_ok`, `_e1`, `_e2`),
  each proved by `rw [f.eq_def]; simp [struct, Lynx.Term.getMapKeys, hl, hr, Erlang.maps.«update/3»,
  Lynx.Term.mapPut]`. Everything else (decline/accept, `bare_free?`, `skeleton`) is stated over `Good`'s
  shapes, so each later induction is a page, not a new proof.
- **Use the generated equation theorems for an "otherwise" clause.** `f.eq_3 _ _ (fun k t h => hn k t h)`
  rewrites a clause that carries negative side conditions. A `split` with `first | … | …` alternatives is
  not safe there: an `exact … (by simp …)` that fails inside the second alternative reports its unsolved
  goal as an error even though `first` moved on.
- **Anonymous constructors swallow `by …; exact …`.** `exact ⟨r, hs, by rw [h]; exact foo⟩` leaves the
  rewritten goal open; `refine ⟨r, hs, ?_⟩` then `rw [h]` then `exact foo` does not.
- **Say which mutant survives.** Replacing the last `literal?/1` clause (`not (is_map(v) or is_tuple(v))`)
  by `true` is not rejected: no tree in the domain reaches it, because maps and tuples are outside it. The
  moduledoc names that edge; the mutant that makes every struct a literal is rejected at `lit_good`.


### A law over the update path of a lens (a prior row, a hold, and a function the lens takes)

- **Pass the production function, not an identity.** `collapse_writes(entry, name)` takes the
  column-name function. With `fn c -> c end` the held column is an atom and the stored row's names are
  compared as strings, so a hold never matches: the insert-path laws were green for a lens whose update
  path was a no-op. The update law passes `fn c -> Atom.to_string(c) end`, and the postlude learns one
  fact (`atom_to_binary` of an atom, and two such binaries are `==` iff the atoms are equal).
- **A stored `false` is a value.** `Enum.find_value/2` returns the first *truthy* result: a prior row
  `{flag: false}` read as "absent". A law whose prior ranges over `true`, `false`, `nil` and absent
  finds it; one that ranges over `true` and absent does not. Probe the update path with each of the four
  before writing the text.
- **Read the code for each state kind before writing the row.** The text said every state that omits a
  column holds it; the `:otherwise` state's omission is the fallback literal (`nil`), not a hold. The
  proof was impossible until the spec said so.
- **A map's order is unspecified; say it through lookups.** `Term.map` entries enumerate in
  `mapEntries` order: state the spec over `Map.to_list(p)` first match, and in the postlude relate the
  code's lookup to it with `getL_eq_lookup` and `mapLookup_mapEntries`, never to a position.
- **Idempotence is a characterisation, not a pointwise equality.** The second put reads the first put's
  row as its prior. Prove once that a column's answer is a function of the *first* state that matches
  (`sc3_first`: `find?` over the states, then that state's cell), and the second put's row equals the
  first's whenever the prior's value at the column is that answer; later states with the same value need
  no case.
- **Make a computed list opaque before simp sees it.** `obtain ⟨U, hU⟩ : ∃ U, U = f …` instead of
  `let U := f …`: `simp` unfolds a `let` into every hypothesis and the rewrite with `Map.new/1` no
  longer matches.
- **A mutant's rejection is the point at which the proof breaks.** Run each cold and name the lemma.
  The hold that ignores the prior fails at `ev_hold_P`; the one that reads a different column, and the one
  that answers `false` for an absent column, at `stored_in_tr`; an `:otherwise` state that holds, at
  `cw_tr`; a state whose `set:` is ignored, at `soh_tr`. Restoring the old `find_value` is rejected too,
  and the unit test the fix added catches it without Lean.


## Review checklist

- [ ] Law text approved on its ticket before the proof was written
- [ ] `requires:` has a concrete witness; the domain is finite or the law is concrete
- [ ] moduledoc states what is proven and what is measured, and any `reaches:` caveat
- [ ] the group's `cutoff_impls` / `termination_suffix` are justified by the inputs
- [ ] every `laws/*_test.exs` green one file at a time with `LYNX_CACHE=0` (a warm-cache pass proves nothing: see "A group's postludes must be reachable")
- [ ] no law narrowed, no `trust: :native` in a committed law
- [ ] no map passed into, or destructured by, the function the law calls
- [ ] no law literal at or over 32 bytes unless its `lynx_literal_*` name is in the proof
- [ ] every new `laws/*.exs` has the SPDX header
- [ ] a proof that consumes a depth binder opens with `⟨1, fun depth hdepth => by cases
      depth …` — not `fun _ _`, which strands every dispatcher call
- [ ] postlude files are warning-free (diagnostics fail the run)
- [ ] no `rescue`-based stdlib call on the law's path (seamed off, as `strip_hyphens` is)
- [ ] each recursive def is unfolded only after its argument is a constructor
- [ ] law-path helpers recurse over lists, not over binary tails (well founded never unfolds)
- [ ] a concrete law's proof is `refine ⟨0, _⟩; rfl` or names the first unreduced model in its moduledoc
- [ ] a postlude shared by two groups names only functions both reach (else split it)
- [ ] a law over a list of any length states its answer with helpers recursed differently from the code, and its `requires:` names only the shape (canonical arguments make `===` structural for any value)
- [ ] a law's hypotheses that another group proves are restated, and the link between the two groups is named as unproven
- [ ] a hook the law passes in cannot be mistaken for a value the spec destructures, and a mutant the domain cannot reach is named in the moduledoc
- [ ] a law over an update path passes the production hook, ranges its prior over `true`, `false`, `nil` and absent, and a mutant that ignores the prior is rejected
- [ ] a grouping or lookup over a map is a fold the law proves by an invariant over `mapLookup`, compared with `===`, not `Enum.group_by/3`
