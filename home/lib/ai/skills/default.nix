# Shared utilities for AI assistant skill file management.
# Used by claude-code and cursor modules.
{ lib, pkgs }:
let
  inherit (import ../tools { inherit pkgs; }) processFrontmatter;

  # Read skill subdirectories from a directory, returning an attrset of name -> path.
  # A valid skill is a subdirectory containing a SKILL.md file.
  readSkillDir =
    dir:
    let
      entries = builtins.readDir dir;
    in
    lib.mapAttrs (name: _: dir + "/${name}") (
      lib.filterAttrs (
        name: type: type == "directory" && builtins.pathExists (dir + "/${name}/SKILL.md")
      ) entries
    );

  # Process a single skill directory: copy all files, then overwrite SKILL.md
  # with the variant-filtered version. The output is a real directory holding
  # real files (not symlinks) — load-bearing for the codex `recursive = false`
  # case, where the directory itself is symlinked but SKILL.md must stay a real
  # file (codex ignores symlinked SKILL.md files).
  processSkill =
    variant: name: path:
    processSkillWithReferences variant name path [ ];

  # As processSkill, also copying each of `references` into the skill's
  # references/ directory under its referenceName. Clashes are not checked here;
  # see referenceClashes.
  processSkillWithReferences =
    variant: name: path: references:
    pkgs.runCommand "skill-${variant}-${name}" { } (
      ''
        mkdir -p $out
        cp -r ${path}/* $out/
        chmod -R u+w $out
      ''
      + lib.optionalString (references != [ ]) ''
        mkdir -p $out/references
        ${lib.concatMapStrings (ref: ''
          cp ${ref} $out/references/${lib.escapeShellArg (referenceName ref)}
        '') references}
      ''
      + ''
        ${processFrontmatter}/bin/process-frontmatter ${variant} ${path}/SKILL.md > $out/SKILL.md
      ''
    );

  # The file name a reference is installed under. A path directly in the store
  # (e.g. from pkgs.writeText) carries a hash prefix, which is dropped.
  referenceName =
    ref:
    let
      base = baseNameOf ref;
    in
    if dirOf (toString ref) == builtins.storeDir then builtins.substring 33 (-1) base else base;
in
{
  inherit processSkill referenceName;

  # Names in `references` (a list of paths) that clash with a file already in
  # `skillPath`'s references/ directory, or with another entry of the list.
  referenceClashes =
    skillPath: references:
    let
      refsDir = skillPath + "/references";
      existing = lib.optionals (builtins.pathExists refsDir) (
        builtins.attrNames (builtins.readDir refsDir)
      );
      names = map referenceName references;
      duplicated = lib.filter (n: lib.count (m: m == n) names > 1) names;
    in
    lib.unique (lib.filter (n: builtins.elem n existing) names ++ duplicated);

  # Path to the built-in skills directory, for consumers to include in skillsDirs.
  builtinSkillsDir = ./.;

  # Build skill files for home.file, checking for conflicts.
  #
  # Arguments:
  #   variant: Target variant ("cc", "cursor", or "codex") for frontmatter filtering
  #   targetDir: Target directory relative to home (e.g., ".claude/skills")
  #   skillsDirs: List of paths to skill directories
  #   recursive: When true (default), home.file recreates the directory tree with
  #     symlinked files inside a real directory. When false, the skill directory
  #     itself is symlinked. Codex requires the latter: it follows symlinked skill
  #     directories but ignores symlinked SKILL.md files.
  #   extraReferences: Attrset of skill name -> list of paths, each copied into
  #     that skill's references/ directory. Consumers check clashes separately
  #     (home/ai-skills.nix asserts on referenceClashes).
  #
  # Returns: {
  #   files: Attribute set suitable for home.file
  #   conflicts: List of conflicting skill names (for assertions)
  # }
  mkSkillFiles =
    {
      variant,
      targetDir,
      skillsDirs,
      recursive ? true,
      extraReferences ? { },
    }:
    let
      merged =
        builtins.foldl'
          (
            acc: dir:
            let
              dirSkills = readSkillDir dir;
              dirNames = builtins.attrNames dirSkills;
              newConflicts = builtins.filter (name: builtins.hasAttr name acc.skills) dirNames;
            in
            {
              skills = acc.skills // dirSkills;
              conflicts = acc.conflicts ++ newConflicts;
            }
          )
          {
            skills = { };
            conflicts = [ ];
          }
          skillsDirs;

      skillFiles = lib.mapAttrs' (
        name: path:
        lib.nameValuePair "${targetDir}/${name}" {
          source = processSkillWithReferences variant name path (extraReferences.${name} or [ ]);
          inherit recursive;
        }
      ) merged.skills;
    in
    {
      files = skillFiles;
      inherit (merged) conflicts;
    };
}
