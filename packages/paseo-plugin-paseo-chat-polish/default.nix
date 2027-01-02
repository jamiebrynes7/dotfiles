{
  lib,
  stdenv,
  buildNpmPackage,
  fetchFromGitHub,
  autoPatchelfHook,
}:
# Bumped by hand with ./bump.sh even though upstream tags releases: plugin server
# code runs unsandboxed as the daemon user, so every update is a reviewed commit
# rather than a nightly auto-update PR.
buildNpmPackage {
  pname = "paseo-plugin-paseo-chat-polish";
  version = "0.21.5";

  src = fetchFromGitHub {
    owner = "lthieu96";
    repo = "paseo-chat-polish";
    rev = "b1ab010b180ba59672a32cb5aa32b1affbd51f1a";
    hash = "sha256-eNihkk50p4ZEJ53sMfSr6t+wpevHCXWb9xsKMQCgZQg=";
  };

  npmDepsHash = "sha256-4lXUt3JOwjm4VQ8Udycu75rtTly8BjAqT2RSydT0SDc=";

  # Upstream shrinks only four of the pills above the composer to 24px, by test id;
  # every other one, such as last-response's, keeps Paseo's 32px. Match the whole row
  # instead. `:where()` keeps the rule's specificity, so the parent pill's own padding
  # rule after it still wins. Drop this once upstream's rule covers plugin pills.
  postPatch =
    let
      pills = ''[data-testid="subagents-track-header"], [data-testid="background-work"], [data-testid="composer-diff-stat-pill"], [data-testid="composer-parent-agent-pill"]'';
      row = '':where([data-testid="composer-track-scroll"]) [role="button"]'';
    in
    ''
      substituteInPlace client/web/restyle-css.ts \
        --replace-fail ${lib.escapeShellArg ":is(${pills}) { height: 24px"} \
          ${lib.escapeShellArg ":is(${pills}, ${row}) { height: 24px"}
    '';

  # The manifest's `build` step (`npm ci --omit=dev --ignore-scripts`) only runs for
  # git installs, never for a directory source, so it is reproduced here. sharp ships
  # prebuilt per-platform binaries as optional dependencies, so no install script is
  # needed.
  npmFlags = [
    "--omit=dev"
    "--ignore-scripts"
  ];
  dontNpmBuild = true;

  # sharp's prebuilt libvips links against a generic glibc layout.
  nativeBuildInputs = lib.optional stdenv.hostPlatform.isLinux autoPatchelfHook;
  buildInputs = lib.optional stdenv.hostPlatform.isLinux stdenv.cc.cc.lib;

  # Only what package.json's `files` publishes, plus the production node_modules;
  # sharp is loaded at runtime from the plugin's own directory.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/images
    cp -r paseo-plugin.json package.json index.client.tsx index.server.ts client server shared node_modules $out/
    cp images/icon.png $out/images/
    runHook postInstall
  '';
}
