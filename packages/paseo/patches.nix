# Source patches applied to upstream Paseo, one entry per patch. default.nix turns each
# entry into a `substituteInPlace --replace-fail` in postPatch, then checks that
# `marker` appears exactly `count` times (default 1) in `file`, and that it reached the
# compiled `compiled` module in $out. Put `marker` inside a replacement, as a comment or
# a string, so those checks can find it; keep it quote-free, since it may land in a
# TypeScript string literal.
[
  # Nix owns $PASEO_HOME/config.json, and the daemon's atomic save would rename a temp
  # file over the store symlink. Refuse the write so a Settings/CLI edit fails loudly
  # instead of surviving until the next home-manager switch silently reverts it.
  # Scoped to savePersistedConfig{,Async}: writePrivateFileAtomic{,Sync} is shared
  # with the managed-plugin sources.json and other daemon state that must stay
  # writable. Both save functions open with the same serialize line, so one anchor
  # guards each, and count = 2 fails the build if upstream reshapes one of them (the
  # async one is what the daemon's Settings path uses). throwIfNoEntry: a fresh
  # PASEO_HOME has no config.json yet, and `paseo onboard` must still be able to
  # create it.
  rec {
    name = "config-write-guard";
    file = "packages/server/src/server/persisted-config.ts";
    compiled = "persisted-config.js";
    marker = "config.json is managed by Nix; edit dotfiles.programs.paseo (settings or plugins) and run a home-manager switch";
    count = 2;
    replacements = [
      {
        from = ''import { existsSync, readFileSync } from "node:fs";'';
        to = ''import { existsSync, lstatSync, readFileSync } from "node:fs";'';
      }
      {
        from = "const data = serializePersistedConfig(config);";
        to = ''
          if (lstatSync(configPath, { throwIfNoEntry: false })?.isSymbolicLink()) { throw new Error("${marker}"); }
            const data = serializePersistedConfig(config);'';
      }
    ];
  }

  # Claude Code sends a "stop-hook-error" notice whenever a Stop hook blocks a turn,
  # and since 0.19 the daemon turns every Claude notice into a warning row. The
  # agent-status plugin's Stop hook blocks by design whenever an agent ends a turn
  # without set_status, so each of those turns left a "stop hook problem" row. Skip
  # the row but keep the log line above it, so a hook that really fails still shows
  # in the daemon log.
  rec {
    name = "skip-stop-hook-notice-rows";
    file = "packages/server/src/server/agent/providers/claude/agent.ts";
    compiled = "agent.js";
    marker = "dotfiles: no timeline row for stop-hook notices";
    replacements = [
      {
        from = "// Claude Code's transcript shortcut only works in its terminal UI.";
        to = ''
          if (message.key === "stop-hook-error") return; // ${marker}
              // Claude Code's transcript shortcut only works in its terminal UI.'';
      }
    ];
  }

  # An agent created over a client connection (`paseo run`, schedules) has no parent
  # to inherit a mode from, so with no --mode it reaches the provider with none, and
  # the Claude provider then starts in "default" (Always Ask) even though the catalog
  # advertises "auto" as its default. The app hides this by always sending a mode.
  # Fill in the advertised default instead, but never an unattended (bypass) one, and
  # leave MCP-created children to inherit their parent's mode as before.
  rec {
    name = "parentless-create-default-mode";
    file = "packages/server/src/server/agent/provider-snapshot-manager.ts";
    compiled = "provider-snapshot-manager.js";
    marker = "dotfiles: parentless creates use the provider default mode";
    replacements = [
      {
        from = "requestedMode: input.requestedMode,";
        to = ''
          requestedMode:
                  input.requestedMode ??
                  (parent
                    ? undefined
                    : entry.modes?.find((mode) => mode.id === entry.defaultModeId && mode.isUnattended !== true)
                        ?.id), // ${marker}'';
      }
    ];
  }
]
