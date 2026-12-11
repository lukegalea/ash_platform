# Development environment for this package: the BEAM CI tests on (OTP 27, Elixir 1.18),
# with mix and hex state kept inside the project. `devenv shell`, or `direnv allow` with the
# .envrc. Agent tooling (Expert, serena) runs inside it through the elixir-workbench plugin;
# see "Agent tooling" in the README.
{ pkgs, config, ... }:

let
  beam = pkgs.beam.packages.erlang_27;
  stateDir = config.devenv.state;
in
{
  name = "ash_platform";

  languages.erlang = {
    enable = true;
    package = beam.erlang;
  };

  languages.elixir = {
    enable = true;
    package = beam.elixir_1_18;
  };

  env = {
    MIX_HOME = "${stateDir}/mix";
    HEX_HOME = "${stateDir}/hex";
    ERL_AFLAGS = "-kernel shell_history enabled";
  };

  enterShell = ''
    mkdir -p "$MIX_HOME" "$HEX_HOME"
    export PATH="$MIX_HOME/bin:$MIX_HOME/escripts:$HEX_HOME/bin:$PATH"
    # A BEAM sizes its port table from the fd limit; an unlimited one costs gigabytes per VM.
    if [ "$(ulimit -Hn)" = unlimited ] || [ "$(ulimit -Hn)" -gt 65536 ]; then
      ulimit -n 65536
    fi
  '';
}
