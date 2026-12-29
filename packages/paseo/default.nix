{
  lib,
  stdenv,
  callPackage,
  fetchFromGitHub,
}:

let
  release = builtins.fromJSON (builtins.readFile ./hashes.json);

  src = fetchFromGitHub {
    owner = "getpaseo";
    repo = "paseo";
    rev = release.tag;
    hash = release.src.hash;
  };

  # IFD: importing a file out of `src` builds that fetch during *evaluation*, so
  # any config touching paseo needs network on a cold machine, and `nix flake
  # show`/`check` are no longer offline-pure. This is the only package here that
  # does it. Accepted deliberately — the FOD is small and deterministic, and
  # calling upstream's own package.nix is what keeps us from forking their source
  # filter and build phases. If it ever needs to go, the escape is to vendor a
  # copy of nix/package.nix into this directory and have update.sh refresh it.
  # Revisit before adding a second IFD package.
  #
  # npmDepsHash is an explicit argument upstream added for downstream flakes on a
  # different nixpkgs. The hash recorded at a release tag is reliably stale (the
  # workflow that repairs it lands on main *after* the tag), and ours has to be
  # computed against our own nixpkgs anyway, so update.sh owns it.
  daemon = callPackage "${src}/nix/package.nix" { inherit (release) npmDepsHash; };

  # One substituteInPlace per entry in ./patches.nix, each followed by a marker count
  # so an anchor upstream duplicated (substituteInPlace replaces every match) or a
  # replacement that dropped its marker fails here rather than shipping.
  sourcePatches = import ./patches.nix;

  applyPatch = p: ''
    substituteInPlace ${lib.escapeShellArg p.file} ${
      lib.concatMapStringsSep " " (
        r: "--replace-fail ${lib.escapeShellArg r.from} ${lib.escapeShellArg r.to}"
      ) p.replacements
    }
    found=$(grep -cF ${lib.escapeShellArg p.marker} ${lib.escapeShellArg p.file})
    if [ "$found" -ne ${toString (p.count or 1)} ]; then
      echo "paseo: patch ${p.name}: expected ${toString (p.count or 1)} marker(s) in ${p.file}, found $found" >&2
      exit 1
    fi
  '';

  # --replace-fail proves the source changed; this proves the change reached $out.
  # Only the compiled module counts: a source map or shipped .ts would also match.
  checkPatch = p: ''
    if ! grep -rq --include=${lib.escapeShellArg p.compiled} ${lib.escapeShellArg p.marker} "$out/lib/paseo"; then
      echo "paseo: patch ${p.name} applied but is missing from the built ${p.compiled}" >&2
      exit 1
    fi
  '';
in
daemon.overrideAttrs (old: {
  # Metro's web export Babel-transforms packages/protocol's generated
  # ws-outbound.aot.js (~12 MB) in a single worker. Node's default heap is
  # 2 GB on machines under 15 GB of RAM and 4 GB above, so on a 7 GB
  # macos-latest runner the worker dies on that file and the bundle hangs at
  # 99.9% or fails with no message. Upstream sets this same value in
  # nix/desktop-package.nix but not in the nix/package.nix we build; drop it
  # once the daemon package carries it too.
  env = (old.env or { }) // {
    NODE_OPTIONS = "--max-old-space-size=4096";
  };

  # See ./patches.nix for what each patch does and why.
  postPatch = (old.postPatch or "") + lib.concatMapStrings applyPatch sourcePatches;

  postInstall = (old.postInstall or "") + lib.concatMapStrings checkPatch sourcePatches;

  # Prove that $out ships a node-pty that works. Only the forked terminal worker
  # requires the addon, so without it (or without the spawn-helper that darwin execs
  # from the same directory) the daemon starts and runs agents normally while every
  # terminal fails with "Terminal worker is not running".
  #
  # Upstream's scripts/trace-daemon.mjs picks the files to ship. Resolve node-pty from
  # the module that uses it, as node does at runtime, because npm moves the package
  # between node_modules directories from one lockfile to the next. This is an install
  # check rather than part of postInstall so that it loads the addon as fixupPhase
  # (autoPatchelf, strip) left it.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    node ${./check-node-pty.cjs} "$out/lib/paseo"

    runHook postInstallCheck
  '';

  passthru = (old.passthru or { }) // {
    # The signed upstream release bundle, not a local electron-builder run, and
    # deliberately not derived from `daemon` — a host that only wants the app
    # pays the eval-time source fetch and the release zip, never the npm build.
    #
    # Hung off passthru rather than living in its own packages/ directory so this
    # darwin-only artifact never enters flake.nix's package or check sets on
    # x86_64-linux. The throw is lazy: it fires only if something forces it.
    desktop =
      if stdenv.hostPlatform.system == "aarch64-darwin" then
        callPackage ./desktop.nix { inherit release; }
      else
        throw "pkgs.dotfiles.paseo.desktop is only available on aarch64-darwin";
  };
})
