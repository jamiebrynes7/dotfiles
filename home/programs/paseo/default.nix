{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.programs.paseo;

  configFormat = pkgs.formats.json { };

  # home.sessionPath is written for a shell, so an entry may spell out $HOME (the
  # claude-code and codex modules both contribute "$HOME/.local/bin"). Neither
  # systemd's Environment= nor launchd's EnvironmentVariables expands that, so
  # resolve it here — which also lets lib.unique collapse those entries against
  # the explicit ~/.local/bin below.
  expandHome =
    lib.replaceStrings
      [ "\${HOME}" "$HOME" ]
      [
        config.home.homeDirectory
        config.home.homeDirectory
      ];

  # launchd agents get no login-shell environment, and a systemd user unit has no
  # inherited PATH worth the name either, so the daemon needs an explicit one.
  # home.sessionPath is carried in because it is the config's own answer to "what
  # belongs on PATH" — it otherwise reaches only shells, via hm-session-vars.sh in
  # .zshenv, and agents spawned by the daemon never see it. A shell-level fix
  # cannot cover them: claude-code snapshots its own PATH and re-exports it over
  # whatever .zshenv computed.
  #
  # ~/.local/bin is still listed explicitly because that is where the claude-code
  # module installs its `claude` wrapper — without it the daemon cannot spawn
  # agents at all, and that must not depend on another module having contributed a
  # sessionPath entry.
  servicePath = lib.concatStringsSep ":" (
    lib.unique (
      cfg.extraPath
      ++ map expandHome config.home.sessionPath
      ++ [
        "${config.home.homeDirectory}/.local/bin"
        "${config.home.homeDirectory}/.nix-profile/bin"
        "${config.home.homeDirectory}/.local/state/nix/profile/bin"
        "/etc/profiles/per-user/${config.home.username}/bin"
        "/run/current-system/sw/bin"
        "/nix/var/nix/profiles/default/bin"
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ "/run/wrappers/bin" ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ "/opt/homebrew/bin" ]
      # Not Darwin-only: Linux hosts install tools there too (on devboxes, the
      # xdg-open wrapper that forwards URLs to the laptop). After the Nix
      # profiles, matching a login shell, so it never shadows Nix-managed tools.
      ++ [
        "/usr/local/bin"
        "/usr/bin"
        "/bin"
        "/usr/sbin"
        "/sbin"
      ]
    )
  );

  serviceEnv = {
    PASEO_HOME = cfg.dataDir;
    PASEO_LISTEN = "${cfg.listenAddress}:${toString cfg.port}";
    PATH = servicePath;
  }
  // lib.optionalAttrs (cfg.hostnames == true) { PASEO_HOSTNAMES = "true"; }
  // lib.optionalAttrs (lib.isList cfg.hostnames && cfg.hostnames != [ ]) {
    PASEO_HOSTNAMES = lib.concatStringsSep "," cfg.hostnames;
  }
  // cfg.environment;

  # Relay is never enabled: upstream's default dials app.paseo.sh, and there is
  # no option here to turn that on by accident.
  serverArgs = [ "--no-relay" ];

  serverCommand = "${cfg.package}/bin/paseo-server";

  # Neither systemd's Environment= nor launchd's EnvironmentVariables performs
  # command substitution, so anything resolved at runtime has to be applied by
  # something running between the unit and the server.
  launcher = pkgs.writeShellScript "paseo-launcher" ''
    set -euo pipefail

    # Assigning first, rather than piping into the loop, is what makes a failing
    # command fatal: `set -e` does not fire on the left-hand side of a pipe, and
    # a daemon that came up missing its hostname or its password would present
    # as a networking fault rather than a startup failure.
    environment="$(${cfg.environmentCommand})"

    while IFS= read -r line; do
      case "$line" in
        "" | \#*) continue ;;
        [A-Za-z_]*=*) export "$line" ;;
        *)
          echo "paseo: environmentCommand emitted a line that is not NAME=value: $line" >&2
          exit 1
          ;;
      esac
    done <<< "$environment"

    exec ${serverCommand} ${lib.escapeShellArgs serverArgs}
  '';

  startCommand =
    if cfg.environmentCommand != null then [ "${launcher}" ] else [ serverCommand ] ++ serverArgs;

  dataDirRelative = lib.removePrefix "${config.home.homeDirectory}/" cfg.dataDir;

  # The daemon writes DEFAULT_PERSISTED_CONFIG only when config.json is absent
  # (loadPersistedConfig in persisted-config.ts), and it never is once home-manager
  # links one. Every field in PersistedConfigSchema is optional with no zod-level
  # default, so these two have to come from here or every host silently loses them.
  creationDefaults = {
    daemon.cors.allowedOrigins = [ "https://app.paseo.sh" ];
    app.baseUrl = "https://app.paseo.sh";
  };

  # The global switch follows whether anything would actually run, so turning off the
  # default catppuccin plugin (and adding nothing else) leaves a host as it was before
  # plugins existed, rather than with plugins on and nothing enabled.
  pluginEntries = lib.optionalAttrs (cfg.plugins != { }) {
    pluginsEnabled = lib.any (plugin: plugin.enable) (lib.attrValues cfg.plugins);
    plugins = lib.mapAttrs (_: plugin: {
      source = "directory";
      # Interpolation, not toString: a path literal is copied to the store with
      # string context, so the plugin stays in the closure and survives GC.
      path = "${plugin.package}";
      enabled = plugin.enable;
    }) cfg.plugins;
  };

  # Plugin agent tools reach agents only through Paseo's injected MCP server, and
  # injecting it also hands every agent Paseo's own tools: spawning and killing
  # agents, driving terminals, answering permission prompts. So every built-in is
  # denied unless allowlisted. The names come from the pinned source rather than a
  # list kept here, so a tool added upstream is denied the day it lands. The source
  # is the fetch packages/paseo already builds during eval, so this adds no second
  # import-from-derivation.
  paseoSource = cfg.package.src;
  readPaseoSource = file: builtins.readFile "${paseoSource}/${file}";
  captures = regex: text: lib.flatten (lib.filter lib.isList (builtins.split regex text));

  # Paseo's registerTool only accepts names that are keys of this one record.
  toolMetadataSource = readPaseoSource "packages/server/src/server/agent/tools/tool-metadata.ts";
  builtinToolNames = captures "([A-Za-z0-9_]+): [{]" toolMetadataSource;
  # One per tool, so a key the pattern above misses shows up as a count mismatch.
  builtinToolGroups = captures ''group: "([a-zA-Z]+)"'' toolMetadataSource;

  # Providers Paseo ships, including the ones its bundled provider plugins register.
  # The policy is per provider, so a provider missing here would get every built-in;
  # a third-party provider plugin is not covered.
  coreProviderIds = captures ''"([a-z][a-z0-9-]*)"'' (
    lib.concatStrings (
      captures ''BUILTIN_PROVIDER_IDS = \[([^]]*)]'' (
        readPaseoSource "packages/protocol/src/provider-config.ts"
      )
    )
  );
  # A provider that `requiresConfiguration` stays out of the provider list until it
  # has a config entry, and a policy entry counts as one, so those get the policy
  # only once configured through `settings`.
  bundledProviderPluginIds =
    lib.concatMap
      (
        dir:
        let
          source = readPaseoSource "plugins/${dir}/server/provider.ts";
          ids = lib.take 1 (captures ''id: "([a-z][a-z0-9-]*)"'' source);
          configured = lib.any (id: cfg.settings ? agents.providers.${id}) ids;
        in
        if lib.hasInfix "requiresConfiguration: true" source && !configured then [ ] else ids
      )
      (
        lib.filter (lib.hasSuffix "-provider") (lib.attrNames (builtins.readDir "${paseoSource}/plugins"))
      );
  builtinProviderIds = coreProviderIds ++ bundledProviderPluginIds;

  toolPolicy = {
    daemon.mcp.injectIntoAgents = true;
    agents.providers = lib.genAttrs builtinProviderIds (_: {
      paseoTools.disabledTools = lib.subtractLists cfg.builtinTools.allow builtinToolNames;
    });
  };

  # cfg.settings last, so an explicit `pluginsEnabled = false` stays expressible.
  # Deep-merged at every layer: a shallow `//` would let `settings.plugins` replace
  # the whole generated plugins record instead of adding to it.
  renderedSettings = lib.foldl' lib.recursiveUpdate { } [
    creationDefaults
    pluginEntries
    toolPolicy
    cfg.settings
  ];

  repoProfilesLib = import ../../lib/paseo-repo-profiles { inherit lib pkgs; };
  repoProfiles = repoProfilesLib.render {
    inherit (cfg) repoProfiles;
    dataDir = "${config.xdg.dataHome}/paseo-repo-profiles";
  };

  invalidPluginIds = lib.filter (id: builtins.match "[a-z][a-z0-9-]*" id == null) (
    lib.attrNames cfg.plugins
  );

  # The daemon reads plugins once, in start(); `paseo reload` does not re-activate
  # them. So a changed config (a plugin bump is a new store path in it) takes effect
  # only on a restart. The launchd label is home-manager's own for launchd.agents.paseo.
  #
  # Absolute paths throughout: with home.emptyActivationPath the activation PATH holds
  # neither tool, and under `set -eu` a 127 from onFilesChange aborts the rest of
  # activation. The Linux env mirrors home-manager's own reloadSystemd, which also
  # has to cope with XDG_RUNTIME_DIR being unset under the NixOS module. A failed
  # restart only warns: the switch itself has succeeded by then.
  restartDaemon =
    if pkgs.stdenv.hostPlatform.isDarwin then
      ''
        paseoAgent="gui/$(id -u)/org.nix-community.home.paseo"
        if /bin/launchctl print "$paseoAgent" >/dev/null 2>&1; then
          noteEcho "paseo: config changed, restarting the daemon"
          run /bin/launchctl kickstart -k "$paseoAgent" \
            || warnEcho "paseo: could not restart the daemon; restart $paseoAgent by hand"
        fi
      ''
    else
      ''
        noteEcho "paseo: config changed, restarting the daemon if it is running"
        run env XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
          ${config.systemd.user.systemctlPath} --user try-restart paseo.service \
          || warnEcho "paseo: could not restart the daemon; restart paseo.service by hand"
      '';
in
{
  imports = [
    (lib.mkRemovedOptionModule [ "dotfiles" "programs" "paseo" "repoSkills" ] ''
      Declare repository skills per repository instead:
      dotfiles.programs.paseo.repoProfiles."<host/owner/repo>".skills.<skill> = <directory with SKILL.md>.
      A skill shared by several repositories is one Nix value listed under each.
    '')
  ];

  options.dotfiles.programs.paseo = {
    enable = lib.mkEnableOption "Enable paseo (the `paseo` CLI and `paseo-server` daemon)";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.dotfiles.paseo;
      defaultText = lib.literalExpression "pkgs.dotfiles.paseo";
      description = "The paseo daemon package.";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.paseo";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/.paseo"'';
      description = ''
        Directory for paseo state (`PASEO_HOME`): agent data, config, and logs.

        Leave this at the default if you also use the desktop app. The app
        resolves `PASEO_HOME` from your login shell, and it only recognises (and
        attaches to) an already-running daemon that shares its state directory —
        point them at different directories and you get two daemons fighting over
        the port.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 6767;
      description = "Port for the paseo daemon to listen on.";
    };

    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address for the paseo daemon to bind to.";
    };

    hostnames = lib.mkOption {
      type = lib.types.either (lib.types.enum [ true ]) (lib.types.listOf lib.types.str);
      default = [ ];
      example = [ ".example.com" ];
      description = ''
        Hostnames the daemon accepts in the Host header (DNS rebinding
        protection). Localhost and IP addresses are always allowed. A leading dot
        matches a domain and its subdomains. `true` allows any host.
      '';
    };

    builtinTools.allow = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "list_agents"
        "get_agent_status"
      ];
      description = ''
        Paseo built-in agent tools (its `paseo` MCP server) to leave enabled for every
        provider. Every other built-in is denied, including ones a Paseo update adds,
        so plugin agent tools can be injected without handing agents Paseo's
        orchestration tools. `speak` is always available; Paseo exempts it.
      '';
    };

    settings = lib.mkOption {
      type = configFormat.type;
      default = { };
      example = lib.literalExpression ''
        {
          daemon.mcp = {
            enabled = true;
            injectIntoAgents = false;
          };
          log.file.level = "info";
        }
      '';
      description = ''
        Extra keys merged into `$PASEO_HOME/config.json`, which this module always
        writes and links from the store.

        Nix owns that file whenever `enable` is set: the daemon is patched to throw
        rather than overwrite it, so `paseo daemon set-password`, `paseo onboard` and
        Settings writes fail by design. Set a daemon password with `PASEO_PASSWORD`
        via `environmentCommand` instead — it is read as plaintext and hashed at
        startup.

        These keys are applied last, so they win over the module's own defaults.

        The schema is `PersistedConfigSchema` in
        `packages/server/src/server/persisted-config.ts` upstream.
      '';
    };

    plugins = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            package = lib.mkOption {
              type = lib.types.path;
              description = "Directory holding the plugin's `paseo-plugin.json` and entry points.";
            };
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether the daemon should load this plugin.";
            };
          };
        }
      );
      default = { };
      example = lib.literalExpression ''
        {
          catppuccin-theme.enable = false;
          my-plugin.package = "''${inputs.my-plugins}/plugins/my-plugin";
        }
      '';
      description = ''
        Plugins to configure, keyed by plugin id. Each becomes a `directory` source
        in `config.json` — the only source the persisted schema accepts. `github:`,
        `git:` and `npm:` are install-time syntax the daemon resolves into a local
        directory, so there is nothing else worth expressing here.

        The attribute name is the id the daemon uses. It is deliberately not read
        from the plugin's `paseo-plugin.json`: that read would be
        import-from-derivation, and `packages/paseo` stays the only IFD package.

        `enable = false` keeps a plugin configured but stopped — the declarative
        replacement for the Settings toggle, which a managed config.json reverts.

        `types.path` accepts a derivation or a `"''${src}/plugins/foo"` string, so an
        inline `fetchFromGitHub` works without a `packages/` entry.
      '';
    };

    repoProfiles = lib.mkOption {
      type = repoProfilesLib.profilesType;
      default = { };
      example = lib.literalExpression ''
        let
          deployChecklist = ./skills/deploy-checklist;
        in
        {
          "github.com/owner/repo".skills.deploy-checklist = deployChecklist;
          "github.com/owner/other" = {
            skills.deploy-checklist = deployChecklist;
            settings.autoMode.environment = [ "$defaults" "Branches named me/* are my own." ];
          };
        }
      '';
      description = ''
        Claude agent profiles for particular repositories, keyed by normalised
        `host/owner/repo` (lowercase host, no scheme, user, port or trailing `.git`).
        The repo-profiles Paseo plugin applies a repository's profile to every Claude
        agent created through Paseo in a checkout whose remotes match the key.

        `skills` become one Claude Code plugin per repository, named `<owner>-<repo>`,
        linked at `$XDG_DATA_HOME/paseo-repo-profiles/<owner>-<repo>/plugin`.
        `$XDG_CONFIG_HOME/paseo-repo-profiles/config.json` maps each repository key to
        its links. The links are stable across rebuilds, so a saved agent that
        references one picks up a rebuilt plugin on its next launch.

        `settings` are Claude Code settings, rendered to
        `$XDG_DATA_HOME/paseo-repo-profiles/<owner>-<repo>/settings.json` and passed as
        `--settings`. This is the only way to scope settings Claude Code reads solely
        from user or flag settings (such as `autoMode`) to particular repositories.
        Declarations from several modules merge: attrsets recursively, lists by
        concatenation. Removing a repository's settings later makes its saved agents
        fail to launch until recreated, since Paseo reads the file on every launch.

        Load a plugin by hand with `claude --plugin-dir <link>`, and settings with
        `claude --settings <link>`.
      '';
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        BROWSER = "wsl-open";
      };
      description = ''
        Extra environment variables for the daemon, applied over the computed
        ones. Agent processes the daemon spawns inherit these. Only
        `environmentCommand` takes precedence over this.
      '';
    };

    environmentCommand = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = lib.literalExpression ''
        "''${pkgs.writeShellScript "paseo-env" "echo PASEO_HOSTNAMES=$(get-fqdn)"}"
      '';
      description = ''
        Command run at daemon start whose stdout is parsed as `NAME=value` lines
        and exported into the daemon's environment. For values that are only
        knowable at runtime: a cloud instance's own FQDN, or a secret that must
        not be written to the world-readable store.

        Blank lines and `#` comments are ignored. Values are taken verbatim to
        end of line -- no quote stripping, no expansion -- and a line that is
        not `NAME=value` aborts the start. A non-zero exit aborts the start too,
        so a failed lookup cannot bring the daemon up half-configured.

        Applied after the unit environment, so it overrides both the computed
        `PASEO_*` variables and `environment`. Resolved against the daemon's
        PATH, so a bare command name works; a store path avoids depending on it.
      '';
    };

    extraPath = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Directories prepended to the daemon's PATH.";
    };

    service = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Run the daemon as a user service: a launchd agent on Darwin, a systemd
          user service on Linux. On a headless Linux host the user needs lingering
          enabled (`users.users.<name>.linger = true`) or the daemon stops with
          the last session.
        '';
      };

      logFile = lib.mkOption {
        type = lib.types.str;
        default = "${config.home.homeDirectory}/Library/Logs/paseo.log";
        defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/Library/Logs/paseo.log"'';
        description = "Where the launchd agent writes stdout and stderr (Darwin only).";
      };
    };

    desktop = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Install the Paseo desktop app. Independent of `enable`: this is the
          signed upstream release bundle, so a machine that only wants the app
          builds nothing.

          The app bundles its own daemon but attaches to an already-running one
          sharing its `PASEO_HOME`, so it is safe to enable alongside
          `service.enable`. Do not use the app's "Install CLI" button — it writes
          a shim to ~/.local/bin that shadows the Nix `paseo` and edits ~/.zshrc,
          which home-manager owns.
        '';
      };

      package = lib.mkOption {
        type = lib.types.package;
        default = cfg.package.desktop;
        defaultText = lib.literalExpression "pkgs.dotfiles.paseo.desktop";
        description = "The paseo desktop app package.";
      };
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion =
            !cfg.enable
            || (
              builtinToolNames != [ ]
              && lib.length builtinToolNames == lib.length builtinToolGroups
              && builtinProviderIds != [ ]
            );
          message = "dotfiles.programs.paseo: could not read all of Paseo's built-in tool names or provider ids from its source; the parser in home/programs/paseo/default.nix needs updating for this Paseo version.";
        }
        {
          assertion = !cfg.enable || lib.all (name: lib.elem name builtinToolNames) cfg.builtinTools.allow;
          message = "dotfiles.programs.paseo.builtinTools.allow names tools Paseo does not have: ${lib.concatStringsSep ", " (lib.subtractLists builtinToolNames cfg.builtinTools.allow)}";
        }
        {
          assertion = cfg.service.enable -> cfg.enable;
          message = "dotfiles.programs.paseo.service.enable requires dotfiles.programs.paseo.enable (the unit runs paseo-server).";
        }
        {
          assertion = cfg.desktop.enable -> pkgs.stdenv.hostPlatform.isDarwin;
          message = "dotfiles.programs.paseo.desktop.enable is only supported on Darwin.";
        }
        {
          assertion = !cfg.enable || (lib.hasPrefix "${config.home.homeDirectory}/" cfg.dataDir);
          message = "dotfiles.programs.paseo requires dataDir to be inside the home directory, since config.json is written with home.file.";
        }
        # Fails at switch rather than at daemon start, where a bad id surfaces only as
        # a zod parse error in the log. builtins.match anchors the whole string.
        {
          assertion = invalidPluginIds == [ ];
          message =
            "dotfiles.programs.paseo.plugins ids must match upstream's PluginIdSchema (^[a-z][a-z0-9-]*$): "
            + lib.concatStringsSep ", " invalidPluginIds;
        }
      ];

      # The postPatch guard in packages/paseo protects only the daemon built here.
      # The desktop app is a signed upstream bundle with its own unpatched daemon, so
      # this is the one combination where a managed config.json is unprotected. A
      # warning, not an assertion: starting the daemon by hand is legitimate.
      warnings =
        lib.optional (!cfg.enable && cfg.repoProfiles != { }) ''
          dotfiles.programs.paseo.repoProfiles is set but dotfiles.programs.paseo.enable is not,
          so no repository profiles are installed.
        ''
        ++ lib.optional (cfg.enable && cfg.desktop.enable && !cfg.service.enable) ''
          dotfiles.programs.paseo: config.json is managed by Nix, but nothing on this host
          runs the patched daemon. The desktop app bundles its own unpatched daemon, which
          takes over when no service daemon is running and can overwrite the managed file.
          Set service.enable = true, or expect activation to move clobbered files aside.
        '';
    }

    (lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];

      # mkDefault so a host can point it elsewhere; opting out is `.enable = false`.
      dotfiles.programs.paseo.plugins.catppuccin-theme.package =
        lib.mkDefault pkgs.dotfiles.paseo-plugin-catppuccin-theme;
      dotfiles.programs.paseo.plugins.last-response.package =
        lib.mkDefault pkgs.dotfiles.paseo-plugin-last-response;
      dotfiles.programs.paseo.plugins.direnv.package = lib.mkDefault pkgs.dotfiles.paseo-plugin-direnv;
      dotfiles.programs.paseo.plugins.claude-reauth.package =
        lib.mkDefault pkgs.dotfiles.paseo-plugin-claude-reauth;
      dotfiles.programs.paseo.plugins.paseo-chat-polish.package =
        lib.mkDefault pkgs.dotfiles.paseo-plugin-paseo-chat-polish;
      dotfiles.programs.paseo.plugins.agent-status.package =
        lib.mkDefault pkgs.dotfiles.paseo-plugin-agent-status;

      # The daemon's chmod to 0600 when it loads the file is best-effort (it swallows
      # the EPERM from a root-owned store file), so it reads a store symlink fine.
      #
      # Nix owns this file whenever the module is enabled; the daemon is patched to
      # throw rather than overwrite it (packages/paseo). The old `settings != { }`
      # gate only chose between two flavours of the same clobbering.
      home.file."${dataDirRelative}/config.json" = {
        source = configFormat.generate "paseo-config.json" renderedSettings;
        # paseoConfigBackup moves a regular file aside before linking, but under
        # --dry-run its `run mv` only echoes, and checkLinkTargets would still see the
        # file and fail the dry run. force skips that check; the content is preserved
        # either way.
        force = true;
      };

      # home.file creates the parent at 0755; the daemon expects 0700 and only
      # enforces it on paths it writes itself.
      home.activation.paseoDataDirMode = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run mkdir -p ${lib.escapeShellArg cfg.dataDir}
        run chmod 700 ${lib.escapeShellArg cfg.dataDir}
      '';

      # Never deletes: this is the migration path for a host adopting a managed
      # config, and the recovery path for the desktop app's unpatched bundled daemon.
      # Ordered before checkLinkTargets so a real switch finds nothing in the way;
      # see `force` on the file itself for --dry-run.
      home.activation.paseoConfigBackup = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        paseoConfig=${lib.escapeShellArg "${cfg.dataDir}/config.json"}
        if [ -e "$paseoConfig" ] && [ ! -L "$paseoConfig" ]; then
          paseoBackup="$paseoConfig.daemon-$(date +%Y%m%d%H%M%S)"
          if [[ -v DRY_RUN ]]; then
            warnEcho "paseo: would move daemon-written config.json aside to $paseoBackup"
          else
            warnEcho "paseo: daemon-written config.json moved aside to $paseoBackup"
          fi
          run mv "$paseoConfig" "$paseoBackup"
        fi
      '';
    })

    (lib.mkIf cfg.enable {
      dotfiles.programs.claude-code.skillsDirs = [ ./skills ];
    })

    # Paseo starts Claude agents in its `default` permission mode, which prompts for
    # an unlisted MCP tool, and agents update their status at least once a turn.
    (lib.mkIf (cfg.enable && cfg.plugins.agent-status.enable or false) {
      dotfiles.programs.claude-code.permissions.allow = [ "mcp__paseo__set_status" ];

      # Agents don't call set_status reliably on their own, so this hook sends them back to
      # it before a turn ends. It does nothing outside a Paseo agent with the plugin
      # loaded, since the plugin sets PASEO_STATUS only in those agents' env.
      dotfiles.programs.claude-code.hooks.paseo-agent-status-stop = {
        enable = true;
        event = "Stop";
        hooks = [
          {
            command = lib.getExe pkgs.dotfiles.paseo-plugin-agent-status.stopHook;
            timeout = 10;
          }
        ];
      };
    })

    (lib.mkIf (cfg.enable && cfg.repoProfiles != { }) {
      assertions = map (message: {
        assertion = false;
        inherit message;
      }) repoProfiles.errors;
    })

    # Only once a repository declares something to load: profiles that are all empty
    # install nothing.
    (lib.mkIf (cfg.enable && repoProfiles.links != { }) {
      # Reads the config.json below on every Claude agent creation.
      dotfiles.programs.paseo.plugins.repo-profiles.package =
        lib.mkDefault pkgs.dotfiles.paseo-plugin-repo-profiles;

      xdg.dataFile = lib.mapAttrs' (
        link: source: lib.nameValuePair "paseo-repo-profiles/${link}" { inherit source; }
      ) repoProfiles.links;

      xdg.configFile."paseo-repo-profiles/config.json".source =
        configFormat.generate "paseo-repo-profiles.json" repoProfiles.config;
    })

    (lib.mkIf cfg.service.enable {
      # onChange fires only when the rendered file differs from what is currently at
      # the target path (checkFilesChanged cmps the two), so an unrelated switch does
      # not kill the agent sessions running in the daemon. Comparing against the disk
      # rather than the last generation is also what catches a config the desktop
      # daemon replaced. A switch that changes the unit as well restarts the daemon
      # twice, once here and once from sd-switch, because onFilesChange sorts first.
      home.file."${dataDirRelative}/config.json".onChange = restartDaemon;

      launchd.agents.paseo = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        enable = true;
        config = {
          ProgramArguments = startCommand;
          EnvironmentVariables = serviceEnv;
          KeepAlive = true;
          RunAtLoad = true;
          StandardOutPath = cfg.service.logFile;
          StandardErrorPath = cfg.service.logFile;
        };
      };

      systemd.user.services.paseo = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        Unit = {
          Description = "Paseo - self-hosted daemon for AI coding agents";
          After = [ "network.target" ];
        };
        Service = {
          ExecStart = lib.concatStringsSep " " startCommand;
          Environment = lib.mapAttrsToList (name: value: "${name}=${value}") serviceEnv;
          Restart = "on-failure";
          RestartSec = 5;
          # The server handles SIGTERM with a 10s timeout of its own.
          KillSignal = "SIGTERM";
          TimeoutStopSec = 15;
        };
        Install.WantedBy = [ "default.target" ];
      };
    })

    # Deliberately not gated on cfg.enable: the desktop app is a separate,
    # build-free artifact. mkIf is lazy in its content, so cfg.desktop.package
    # (which throws on non-Darwin) is never forced on Linux.
    (lib.mkIf cfg.desktop.enable {
      home.packages = [ cfg.desktop.package ];
    })
  ];
}
