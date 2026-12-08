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

  # node-pty names its prebuilt-addon directory with node's own `process.platform`
  # and `process.arch` spellings, which are not nixpkgs' spellings.
  nodePlatform = if stdenv.hostPlatform.isDarwin then "darwin" else "linux";
  nodeArch = if stdenv.hostPlatform.isAarch64 then "arm64" else "x64";

  # Sentinel shared by the postPatch guard below and the postInstall assertion.
  # Keep it quote-free: it is interpolated into a TypeScript string literal.
  configGuardMessage = "config.json is managed by Nix; edit dotfiles.programs.paseo (settings or plugins) and run a home-manager switch";

  # Marks the early return the postPatch adds to the Claude provider's notification
  # mapping. Quote-free for the same reason as the guard message above.
  stopHookNoticeMarker = "dotfiles: no timeline row for stop-hook notices";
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

  # Nix owns $PASEO_HOME/config.json, and the daemon's atomic save would rename a temp
  # file over the store symlink. Refuse the write so a Settings/CLI edit fails loudly
  # instead of surviving until the next home-manager switch silently reverts it.
  # Scoped to savePersistedConfig{,Async}: writePrivateFileAtomic{,Sync} is shared
  # with the managed-plugin sources.json and other daemon state that must stay
  # writable. Both save functions open with the same serialize line, so one anchor
  # guards each; the count check fails the build if upstream reshapes one of them
  # (the async one is what the daemon's Settings path uses). throwIfNoEntry: a
  # fresh PASEO_HOME has no config.json yet, and `paseo onboard` must still be
  # able to create it.
  postPatch = (old.postPatch or "") + ''
    configTs=packages/server/src/server/persisted-config.ts
    substituteInPlace "$configTs" \
      --replace-fail 'import { existsSync, readFileSync } from "node:fs";' \
                     'import { existsSync, lstatSync, readFileSync } from "node:fs";' \
      --replace-fail 'const data = serializePersistedConfig(config);' \
                     'if (lstatSync(configPath, { throwIfNoEntry: false })?.isSymbolicLink()) { throw new Error("${configGuardMessage}"); }
    const data = serializePersistedConfig(config);'

    guards=$(grep -cF ${lib.escapeShellArg configGuardMessage} "$configTs")
    if [ "$guards" -ne 2 ]; then
      echo "paseo: expected the config-write guard in 2 save functions, found $guards" >&2
      exit 1
    fi

    # Claude Code sends a "stop-hook-error" notice whenever a Stop hook blocks a turn,
    # and since 0.19 the daemon turns every Claude notice into a warning row. The
    # agent-status plugin's Stop hook blocks by design whenever an agent ends a turn
    # without set_status, so each of those turns left a "stop hook problem" row. Skip
    # the row but keep the log line above it, so a hook that really fails still shows
    # in the daemon log.
    substituteInPlace packages/server/src/server/agent/providers/claude/agent.ts \
      --replace-fail '    // Claude Code'"'"'s transcript shortcut only works in its terminal UI.' \
                     '    if (message.key === "stop-hook-error") return; // ${stopHookNoticeMarker}
    // Claude Code'"'"'s transcript shortcut only works in its terminal UI.'
  '';

  # Ship node-pty's native addon, which upstream's build drops on the floor.
  #
  # Upstream computes the daemon's runtime closure with @vercel/nft, and because
  # nft cannot trace node-pty's runtime-computed `require`, its trace script
  # (scripts/trace-daemon.mjs) copies the addon via an explicit glob rooted at
  # `node_modules/node-pty/prebuilds/<plat>-<arch>`. npm does not hoist node-pty
  # to the workspace root, though -- it resolves under packages/server -- so that
  # glob matches nothing and $out ships no pty.node at all.
  #
  # The failure is quiet and easy to misread: the addon is only required by the
  # forked terminal worker, so the daemon starts, serves the UI and runs agents
  # normally while the worker dies on require. Every terminal then fails with
  # "Terminal worker is not running", which reads like a runtime/permissions
  # problem rather than a missing file.
  #
  # Copy it from where npm actually put it. The prebuilt binary is the right
  # artifact to ship despite upstream's `npm rebuild node-pty`: node-pty's
  # install script is `node scripts/prebuild.js || node-gyp rebuild`, and
  # prebuild.js exits 0 as soon as it sees the prebuilds directory the npm
  # tarball already ships, so node-gyp never runs and build/Release is never
  # created. Copy the whole platform directory rather than pty.node alone --
  # darwin also needs the spawn-helper binary that sits beside it, which
  # unixTerminal.js resolves relative to the addon it loaded.
  #
  # autoPatchelfHook, already wired up upstream with libuv in buildInputs, fixes
  # the prebuilt binary's interpreter and rpath during fixupPhase. It never had
  # anything to do here before, since the file it exists for never reached $out.
  postInstall = (old.postInstall or "") + ''
    ptyDir=packages/server/node_modules/node-pty
    prebuild="$ptyDir/prebuilds/${nodePlatform}-${nodeArch}"

    # Fail loudly rather than shipping another daemon whose terminals are broken:
    # this path is upstream's to change, and the symptom is far from the cause.
    if [ ! -f "$prebuild/pty.node" ]; then
      echo "paseo: no node-pty addon at $prebuild/pty.node" >&2
      echo "paseo: node-pty's layout changed upstream; terminals would silently break." >&2
      exit 1
    fi

    mkdir -p "$out/lib/paseo/$ptyDir/prebuilds"
    cp -a "$prebuild" "$out/lib/paseo/$prebuild"

    if ! grep -rq --include=agent.js ${lib.escapeShellArg stopHookNoticeMarker} "$out/lib/paseo"; then
      echo "paseo: stop-hook notice patch missing from the built daemon" >&2
      exit 1
    fi

    # --replace-fail proves the source changed; this proves the guard reached $out.
    # Only the compiled module counts: a source map or shipped .ts would also match.
    if ! grep -rq --include=persisted-config.js ${lib.escapeShellArg configGuardMessage} "$out/lib/paseo"; then
      echo "paseo: config-write guard missing from the built daemon" >&2
      echo "paseo: the postPatch applied but the file never reached the bundle." >&2
      exit 1
    fi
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
