# Options shared by every assistant that installs the built-in AI skills
# (claude-code, cursor, codex), so one setting reaches all three.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.ai.skills;
  aiSkills = import ./lib/ai/skills { inherit lib pkgs; };
in
{
  options.dotfiles.ai.skills.design-reviewer.extraReferences = lib.mkOption {
    type = lib.types.listOf lib.types.path;
    default = [ ];
    description = ''
      Extra files installed into the design-reviewer skill's references/ directory
      for every assistant, under their own file names. Lets another home-manager
      layer add reference files (e.g. worked examples for one codebase) to the
      skill without defining a skill of its own. A name that matches a file the
      skill already ships, or another entry, fails evaluation.
    '';
  };

  config.assertions = lib.mapAttrsToList (
    name: skill:
    let
      clashes = aiSkills.referenceClashes (aiSkills.builtinSkillsDir + "/${name}") skill.extraReferences;
    in
    {
      assertion = clashes == [ ];
      message = "dotfiles.ai.skills.${name}.extraReferences: these file names clash with the skill's own references/ or with each other: ${lib.concatStringsSep ", " clashes}";
    }
  ) cfg;
}
