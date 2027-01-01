# The mac-app-util input's own package, patched so that a trampoline shows the
# icon of the app it opens instead of AppleScript's script icon.
#
# app-icons.patch is https://github.com/hraban/mac-app-util/pull/44 at
# d90c36aaa2b35a4fe01edb77160574d0979f74a1, offered under CC0. Once upstream has
# merged it and the input is updated, delete this directory and its check in
# flake.nix, and import `inputs.mac-app-util.homeManagerModules.default` in
# home/default.nix directly.
{
  inputs,
  runCommandLocal,
  stdenv,
}:
inputs.mac-app-util.packages.${stdenv.hostPlatform.system}.default.overrideAttrs (old: {
  # Not `patches`: the package's `src` is the single file main.lisp, which
  # patchPhase can't find.
  src = runCommandLocal "main.lisp" { } ''
    cp ${old.src} main.lisp
    chmod u+w main.lisp
    patch main.lisp ${./app-icons.patch}
    cp main.lisp $out
  '';
})
