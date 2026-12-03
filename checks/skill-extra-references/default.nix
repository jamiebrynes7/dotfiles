# Checks dotfiles.ai.skills.design-reviewer.extraReferences: a listed file lands in
# the skill's references/ for claude-code, cursor and codex, next to the files the
# skill ships; and a name that clashes with one of those, or with another entry,
# fails evaluation naming the file.
#
# Not a package: flake.nix callPackages it into `checks`, passing `mkHome`, which
# evaluates a home-manager configuration built from `home/`.
{
  lib,
  pkgs,
  runCommandLocal,
  mkHome,
}:
let
  extra = ./a/extra-reference.md;

  homeWith = references: {
    home.stateVersion = "26.05";
    dotfiles.programs = {
      claude-code.enable = true;
      codex.enable = true;
      cursor.enable = true;
    };
    dotfiles.ai.skills.design-reviewer.extraReferences = references;
  };

  installed = (mkHome (homeWith [ extra ])).config.home.file;
  skillDirs = map (dir: installed."${dir}/design-reviewer".source) [
    ".claude/skills"
    ".cursor/skills"
    ".codex/skills"
  ];

  # The module's assertions alone, so their messages can be read: a home-manager
  # configuration with a failed assertion throws on any read of its config.
  assertionsWith =
    references:
    (lib.evalModules {
      modules = [
        ../../home/ai-skills.nix
        {
          options.assertions = lib.mkOption { type = lib.types.listOf lib.types.unspecified; };
          config = {
            _module.args.pkgs = pkgs;
            dotfiles.ai.skills.design-reviewer.extraReferences = references;
          };
        }
      ];
    }).config.assertions;

  failedMessages =
    references: map (a: a.message) (lib.filter (a: !a.assertion) (assertionsWith references));

  names =
    file: references:
    lib.any (lib.hasInfix "clash") (failedMessages references)
    && lib.all (m: lib.hasInfix file m) (failedMessages references);

  homeEvaluates =
    references:
    (builtins.tryEval (builtins.deepSeq (mkHome (homeWith references)).config.home.file true)).success;

  evalChecks =
    lib.assertMsg (failedMessages [ extra ] == [ ])
      "a non-clashing reference failed: ${toString (failedMessages [ extra ])}"
    && lib.assertMsg (names "go.md" [ ./go.md ]) "a reference named go.md was not reported as a clash"
    && lib.assertMsg (names "extra-reference.md" [
      extra
      ./b/extra-reference.md
    ]) "two references with one name were not reported as a clash"
    && lib.assertMsg (!homeEvaluates [ ./go.md ]) "a home with a clashing reference evaluated";
in
assert evalChecks;
runCommandLocal "skill-extra-references" { } ''
  fail() { echo "FAIL: $1" >&2; exit 1; }
  for skill in ${lib.escapeShellArgs skillDirs}; do
    cmp -s "$skill/references/extra-reference.md" ${extra} \
      || fail "$skill: extra-reference.md was not installed"
    [ -f "$skill/references/go.md" ] || fail "$skill: the skill's own go.md is missing"
    [ -f "$skill/SKILL.md" ] || fail "$skill: SKILL.md is missing"
  done
  touch $out
''
