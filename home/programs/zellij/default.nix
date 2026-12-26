{ config, lib, ... }:
with lib;
let
  cfg = config.dotfiles.programs.zellij;
in
{
  options.dotfiles.programs.zellij = {
    enable = mkEnableOption "Enable zellij";
  };

  config = mkIf cfg.enable {
    programs.zellij = {
      enable = true;
      enableZshIntegration = false;
    };

    # Replaces home-manager's zsh integration, which only skips TERM=dumb.
    # Apps like Paseo and VS Code run `zsh -i -l -c` with no TTY to capture
    # the environment; zellij >= 0.46 opens a GUI terminal window there and
    # blocks the app until it is closed.
    programs.zsh.initContent = mkOrder 200 ''
      if [[ -t 0 && -t 1 && "$TERM" != "dumb" ]]; then
          eval "$(${getExe config.programs.zellij.finalPackage} setup --generate-auto-start zsh)"
      fi
    '';

    # TODO: Convert zellij config into Nix expression.
    xdg.configFile."zellij/config.kdl" = {
      source = ./config.kdl;
    };
  };
}
