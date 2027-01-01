{
  description = "Jamie Brynes's dotfiles";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    nixpkgs-darwin.url = "github:nixos/nixpkgs/nixpkgs-26.11";
    darwin = {
      url = "github:LnL7/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Overlays
    alacritty-themes = {
      url = "github:alexghr/alacritty-theme.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Trampoline .app bundles with stable paths, so a version bump does not move
    # the app out from under the Dock and macOS's permission database.
    # Darwin-only: its `systems` input is nix-systems/default-darwin, so the
    # home-manager module it exports is inert on Linux.
    mac-app-util = {
      url = "github:hraban/mac-app-util";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };
    # crane is nixpkgs-agnostic (no `nixpkgs` input to follow); it reads pkgs
    # from `crane.mkLib pkgs` at call sites.
    crane.url = "github:ipetkov/crane";
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      discoverPackages =
        dir:
        let
          entries = builtins.readDir dir;
        in
        builtins.listToAttrs (
          builtins.map (name: {
            inherit name;
            value = dir + "/${name}";
          }) (builtins.filter (name: entries.${name} == "directory") (builtins.attrNames entries))
        );

      packagePaths = discoverPackages ./packages;

      # Discovers and builds the packages under ./packages. Plain assignment, not
      # a merge with `prev` — `dotfiles` deliberately shadows nixpkgs' own
      # `dotfiles` attribute (a Python tool) with our package set. The `crates` and
      # `ts` overlays (applied after this one) extend the result with
      # `internal.{rustToolchain,rustChecks,tsChecks}`, and `callPackage` auto-fills
      # the `buildLocalRustBin` / `buildPaseoPlugin` helpers they export for the
      # packages that declare them.
      dotfilesOverlay = final: _prev: {
        dotfiles = builtins.mapAttrs (_name: path: final.callPackage path { }) packagePaths;
      };

      defaultOverlays = [
        inputs.alacritty-themes.overlays.default
        dotfilesOverlay
        (import ./crates { inherit inputs; })
        (import ./ts)
      ];

      nixOsPkgs =
        {
          overlays ? [ ],
          system,
        }:
        import inputs.nixpkgs {
          inherit system;
          overlays = overlays ++ defaultOverlays;
          config.allowUnfree = true;
        };

      nixDarwinPkgs =
        {
          overlays ? [ ],
        }:
        import inputs.nixpkgs-darwin {
          system = "aarch64-darwin";
          overlays = overlays ++ defaultOverlays;
          config.allowUnfree = true;
        };

      mkDarwin =
        {
          hostname,
          user,
          home,
          modules ? [ ],
          overlays ? [ ],
        }@args:
        let
          pkgs = nixDarwinPkgs { inherit overlays; };
        in
        inputs.darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          modules = [
            {
              nixpkgs.pkgs = pkgs;
              users.users."${args.user}".home = "/Users/${args.user}";
              networking.hostName = args.hostname;
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                users.${user} = inputs.nixpkgs.lib.modules.importApply ./home {
                  inherit home inputs;
                };
              };
            }
            ./darwin
            ./modules/nix-gc/darwin.nix
            inputs.home-manager.darwinModules.home-manager
          ]
          ++ modules;
        };

      mkNixosSystem =
        {
          system,
          hostname,
          user,
          home,
          modules ? [ ],
          overlays ? [ ],
        }@args:
        let
          pkgs = nixOsPkgs { inherit overlays system; };
        in
        inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            {
              nixpkgs.pkgs = pkgs;
              networking.hostName = args.hostname;
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                users.${user} = inputs.nixpkgs.lib.modules.importApply ./home {
                  inherit home inputs;
                };
              };
            }
            ./modules/nix-gc/nixos.nix
            inputs.home-manager.nixosModules.home-manager
          ]
          ++ modules;
          specialArgs = { inherit inputs; };
        };

      mkHomeManagerSystem =
        {
          system,
          user,
          directory,
          home,
          overlays ? [ ],
        }@args:
        let
          pkgs = nixOsPkgs { inherit overlays system; };
        in
        inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            {
              home = {
                username = user;
                homeDirectory = directory;
              };
            }
            {
              imports = [
                (inputs.nixpkgs.lib.modules.importApply ./home {
                  inherit home inputs;
                })
              ];
            }
            ./modules/nix-gc/home-manager.nix
          ];
        };

      baseShellPkgs =
        pkgs: with pkgs; [
          just
          nil
          nixfmt
        ];

      mkShells =
        {
          extraPackages ? (_: [ ]),
          extraEnv ? (_: { }),
        }:
        let
          mkOne =
            pkgs:
            pkgs.mkShell (
              {
                packages = baseShellPkgs pkgs ++ extraPackages pkgs;
              }
              // extraEnv pkgs
            );
        in
        {
          aarch64-darwin.default = mkOne (nixDarwinPkgs { });
          x86_64-linux.default = mkOne (nixOsPkgs {
            system = "x86_64-linux";
          });
        };

      # Drops packages whose meta.platforms excludes this system (e.g. the
      # macOS-only sudo-prompt), so they stay out of that system's check set.
      mkPackages =
        pkgs:
        pkgs.lib.filterAttrs (_: pkg: pkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform pkg) (
          builtins.removeAttrs pkgs.dotfiles [ "internal" ]
        );

      # `nixfmt --check` gate as a flake check, mirroring crates/'s `rust-fmt`.
      # `fileFilter` over the git-filtered flake source keeps vendored `.direnv`
      # Nix out; `-exec` passes files explicitly (nixfmt 1.2.0 deprecates dir args).
      mkNixfmtCheck =
        pkgs:
        let
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.fileFilter (file: file.hasExt "nix") ./.;
          };
        in
        pkgs.runCommandLocal "nixfmt-check" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
          find ${src} -name '*.nix' -exec nixfmt --check {} +
          touch $out
        '';

      # Evaluates a home-manager configuration built from `home/` and fails on any
      # failed module assertion (home-manager throws on any read of `config`) or
      # eval error anywhere in the home. Eval-only: the activation package's
      # drvPath is recorded with its string context discarded, so building the
      # check builds none of the home closure.
      mkHomeEvalCheck =
        system:
        let
          hm = mkHomeManagerSystem {
            inherit system;
            user = "check";
            directory = "/home/check";
            home = ./checks/home-eval.nix;
          };
        in
        hm.pkgs.writeText "home-eval" (
          hm.pkgs.lib.concatLines (
            [ (builtins.unsafeDiscardStringContext hm.activationPackage.drvPath) ]
            ++ builtins.attrNames hm.config.home.file
          )
        );

    in
    {
      lib = {
        inherit
          mkNixosSystem
          mkDarwin
          mkHomeManagerSystem
          mkShells
          ;
      };
      devShells = mkShells {
        extraPackages = pkgs: [
          pkgs.dotfiles.internal.rustToolchain
          pkgs.nodejs
        ];
        extraEnv = pkgs: {
          RUST_SRC_PATH = "${pkgs.dotfiles.internal.rustToolchain}/lib/rustlib/src/rust/library";
          shellHook = ''
            git config core.hooksPath .githooks
          '';
        };
      };
      packages = {
        aarch64-darwin =
          let
            pkgs = nixDarwinPkgs { };
          in
          mkPackages pkgs
          // {
            # `pkgs.dotfiles.paseo.desktop` is a passthru, and Nix will not walk
            # into a derivation's passthru from a flake output path, so the app
            # needs an explicit alias to be buildable. Darwin only — there is no
            # Linux artifact, and it must stay out of x86_64-linux's check set.
            paseo-desktop = pkgs.dotfiles.paseo.desktop;
          };
        x86_64-linux = mkPackages (nixOsPkgs {
          system = "x86_64-linux";
        });
      };
      checks =
        let
          darwinPkgs = nixDarwinPkgs { };
          linuxPkgs = nixOsPkgs { system = "x86_64-linux"; };
        in
        {
          aarch64-darwin =
            self.packages.aarch64-darwin
            // darwinPkgs.dotfiles.internal.rustChecks
            // darwinPkgs.dotfiles.internal.tsChecks
            // {
              nixfmt = mkNixfmtCheck darwinPkgs;
              paseo-plugin-requirements = darwinPkgs.callPackage ./packages/paseo/plugin-requirements.nix { };
              paseo-repo-profiles = darwinPkgs.callPackage ./home/lib/paseo-repo-profiles/check.nix { };
              # Goes red when an input update breaks the patch.
              mac-app-util = darwinPkgs.callPackage ./home/mac-app-util/package.nix { inherit inputs; };
            };
          x86_64-linux =
            self.packages.x86_64-linux
            // linuxPkgs.dotfiles.internal.rustChecks
            // linuxPkgs.dotfiles.internal.tsChecks
            // {
              nixfmt = mkNixfmtCheck linuxPkgs;
              paseo-plugin-requirements = linuxPkgs.callPackage ./packages/paseo/plugin-requirements.nix { };
              paseo-repo-profiles = linuxPkgs.callPackage ./home/lib/paseo-repo-profiles/check.nix { };
              # Linux only: `mkHomeManagerSystem` always uses `nixOsPkgs`, so a darwin
              # variant would evaluate the non-darwin package set.
              home-eval = mkHomeEvalCheck "x86_64-linux";
              skill-extra-references = linuxPkgs.callPackage ./checks/skill-extra-references {
                mkHome =
                  home:
                  mkHomeManagerSystem {
                    system = "x86_64-linux";
                    user = "check";
                    directory = "/home/check";
                    inherit home;
                  };
              };
            };
        };
      templates = {
        "system/darwin" = {
          path = ./templates/systems/darwin;
          description = "A template for a Darwin system managed with nix-darwin";
        };
        "system/nixos" = {
          path = ./templates/systems/nixos;
          description = "A template for a NixOS system";
        };
        "system/home-manager" = {
          path = ./templates/systems/home-manager;
          description = "A template for a home-manager system";
        };
        "project/go" = {
          path = ./templates/projects/go;
          description = "A template for a Go project";
        };
        "project/typescript" = {
          path = ./templates/projects/typescript;
          description = "A template for a TypeScript project";
        };
      };
    };
}
