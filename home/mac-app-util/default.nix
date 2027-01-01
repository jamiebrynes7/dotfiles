# Upstream's home-manager module, with its activation step running the patched
# package from ./package.nix.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  mac-app-util = pkgs.callPackage ./package.nix { inherit inputs; };
in
{
  # Inert on Linux: mac-app-util's `systems` input is nix-systems/default-darwin,
  # so its `enable` default (does self.packages have this system?) is false there.
  imports = [ inputs.mac-app-util.homeManagerModules.default ];

  # Upstream's module has no package option, so this replaces the whole entry.
  # Apart from the package it is upstream's, word for word. Nothing checks that,
  # so compare the two when the input is updated.
  config = lib.mkIf config.targets.darwin.mac-app-util.enable {
    home.activation.trampolineApps = lib.mkForce (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        fromDir="$HOME/Applications/Home Manager Apps"
        toDir="$HOME/Applications/Home Manager Trampolines"
        ${mac-app-util}/bin/mac-app-util sync-trampolines "$fromDir" "$toDir"
      ''
    );
  };
}
