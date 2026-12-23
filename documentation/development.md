# Working on ash_platform

`devenv.nix` gives the BEAM CI tests on (OTP 27, Elixir 1.18) with mix and hex state kept
inside the project: `devenv shell -- mix test`, or `direnv allow` once to load it in every
terminal. `.tool-versions` names the same versions for mise or asdf.

Agent tooling comes from the [elixir-workbench](https://github.com/lukegalea/omp-elixir-workbench)
plugin, which runs the Expert language server and serena inside that environment.
Claude Code offers to install it when you trust the folder (`.claude/settings.json`). omp
loads it from `~/omp-elixir-workbench` (`.omp/config.yml`, `.omp/lsp.json`).
`~/omp-elixir-workbench/plugins/elixir-workbench/bin/ex-doctor` says which tools are up.

Run `bin/install-hooks` once per clone. Git then runs `.githooks/pre-push` before every push: it
runs `scripts/pre-ci --only push`, the static checks CI runs (format, compile with warnings as
errors and the licence check on `mix.lock`), inside the project's devenv shell when devenv is
installed. CI runs the same script before `mix test`, so the hook and CI check the same list.
