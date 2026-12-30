{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nix-update-script,
  nodejs,
  testers,
}:

buildNpmPackage (finalAttrs: {
  pname = "yuvomi";
  version = "2.104.0";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "ulsklyc";
    repo = "yuvomi";
    tag = "v${finalAttrs.version}";
    hash = "sha256-IqFhMa6cfh5FBqpwfhHW1eF/LfQUSLROmDRU5B5at5M=";
  };

  npmDepsFetcherVersion = 2;
  npmDepsHash = "sha256-BzcfF0mEqcjSlGn8/x/hxaCAciEQqadmIRXcsHiTnD4=";

  # Only used by the browser tests.
  env.PUPPETEER_SKIP_DOWNLOAD = true;

  nativeBuildInputs = [ makeWrapper ];

  # Both packages ship prebuilt binaries and prefer them over compiling. npm
  # rebuild skips the SQLite one, as it does not declare an install script.
  preBuild = ''
    rm -r node_modules/{bcrypt,better-sqlite3-multiple-ciphers}/prebuilds
    npm rebuild --build-from-source bcrypt
    npm run --prefix node_modules/better-sqlite3-multiple-ciphers build-release
  '';

  # The app must not end up below a node_modules directory, where
  # npmInstallHook would put it: the server runs its TypeScript sources
  # directly, and Node.js refuses to strip types there.
  installPhase = ''
    runHook preInstall

    npm prune --omit=dev --no-save --ignore-scripts

    # Keep the compiled addons, drop sources and intermediate build files.
    for module in bcrypt better-sqlite3-multiple-ciphers; do
      find node_modules/$module/build -type f \
        ! -path '*/build/Release/bcrypt_lib.node' \
        ! -path '*/build/Release/better_sqlite3.node' \
        -delete
      find node_modules/$module/build -type d -empty -delete
      rm -rf node_modules/$module/{deps,node-addon-api,src}
    done

    mkdir -p $out/share/yuvomi/scripts
    cp -r CHANGELOG.md dist node_modules package.json public server $out/share/yuvomi
    cp scripts/check-runtime-deps.mjs $out/share/yuvomi/scripts

    makeWrapper ${lib.getExe nodejs} $out/bin/yuvomi \
      --set-default NODE_ENV production \
      --add-flags $out/share/yuvomi/server/index.js

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    node $out/share/yuvomi/scripts/check-runtime-deps.mjs

    runHook postInstallCheck
  '';

  passthru = {
    # In nixpkgs: tests = { inherit (nixosTests) yuvomi; };
    tests.nixos = testers.runNixOSTest {
      imports = [ ./test.nix ];
      nodes.machine.services.yuvomi.package = finalAttrs.finalPackage;
    };
    updateScript = nix-update-script { };
  };

  meta = {
    description = "Self-hosted family planner for calendar, tasks, shopping, meals and budget";
    homepage = "https://github.com/ulsklyc/yuvomi";
    changelog = "https://github.com/ulsklyc/yuvomi/blob/${finalAttrs.src.tag}/CHANGELOG.md";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ arunoruto ];
    mainProgram = "yuvomi";
    platforms = lib.platforms.linux;
  };
})
