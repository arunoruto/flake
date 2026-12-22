# Builds the bundle the way upstream's scripts/build-app.sh does, minus the
# Developer ID signing: the binaries carry only the linker's ad-hoc signature
# and the bundle itself is unsealed, so expect to re-grant Accessibility per
# version. Source builds compile the self-updater out
# (SPACEMAN_RELEASE_BUILD unset), so it never fights the store.
{
  lib,
  rustPlatform,
  fetchFromGitHub,
  versionCheckHook,
  nix-update-script,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  __structuredAttrs = true;
  strictDeps = true;

  pname = "spaceman";
  version = "0.3.8";

  src = fetchFromGitHub {
    owner = "anomalyco";
    repo = "spaceman";
    tag = "v${finalAttrs.version}";
    hash = "sha256-9PZHMMXd+AxHf02Yi5iEaqg+5QkG58z3i/T1CbiZDDQ=";
  };

  cargoHash = "sha256-mB/L+gmFINE9xxnlSBc3PBb/xC/Ee9WX87RVKTZyDrg=";

  # The app executable is spaceman-agent, from the agent/ workspace member.
  # ponytail: upstream pins rust-version = "1.100" but it builds and passes
  # on 1.99; drop --ignore-rust-version once the default rustc is 1.100.
  cargoBuildFlags = [
    "--workspace"
    "--ignore-rust-version"
  ];
  cargoTestFlags = [ "--ignore-rust-version" ];

  # rune-text include_bytes!s its fonts from ../rune/assets in the rune repo,
  # a sibling crate that vendoring renames to rune-<version>.
  postPatch = ''
    ln -s rune-0.0.1 "$NIX_BUILD_TOP/$(stripHash "$cargoDeps")/source-git-0/rune"
  '';

  # Wall-clock deadline on a run-loop wake; misses it on a loaded builder.
  checkFlags = [
    "--skip=macos::tests::window_event_monitor_wakes_parked_run_loop_on_refresh_and_drop"
  ];

  # ponytail: no icon; upstream compiles app/AppIcon.icon with Xcode's actool,
  # which the sandbox lacks.
  postInstall = ''
    app=$out/Applications/Spaceman.app/Contents
    mkdir -p $app/MacOS
    cp app/Info.plist $app/Info.plist
    mv $out/bin/spaceman-agent $app/MacOS/
    mv $out/bin/spaceman $app/MacOS/
    ln -s $app/MacOS/spaceman $out/bin/spaceman
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "macOS tiling window manager with stable logical windows";
    homepage = "https://anoma.ly/spaceman";
    changelog = "https://github.com/anomalyco/spaceman/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ arunoruto ];
    platforms = lib.platforms.darwin;
    mainProgram = "spaceman";
    mainDarwinApp = "Spaceman.app";
  };
})
