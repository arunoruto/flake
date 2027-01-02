{
  lib,
  buildGo127Module,
  buildNpmPackage,
  fetchFromGitHub,
  nix-update-script,
  nodejs_26,
  postgresql_17,
  postgresqlTestHook,
  runCommand,
  testers,
}:

buildGo127Module (finalAttrs: {
  pname = "freereps";
  version = "2.7.1";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "meltforce";
    repo = "FreeReps";
    tag = finalAttrs.version;
    hash = "sha256-d3VAvKu7ujfHvUGYPQ4kAhDstbNFiPTvcijoEMS5h60=";
  };

  sourceRoot = "${finalAttrs.src.name}/server";

  # Made for the repository root.
  patchFlags = [ "-p2" ];
  patches = [
    # Upstream needs TimescaleDB, but only uses it for one SQL function and to
    # partition four tables.
    ./plain-postgresql.patch
    # Lets `database.host` be the directory of a Unix socket.
    ./unix-socket.patch
  ];

  postPatch = ''
    substituteInPlace cmd/freereps/main.go \
      --replace-fail 'RunMigrations(dsn, "migrations")' "RunMigrations(dsn, \"$out/share/freereps/migrations\")"

    # A new version may use more of TimescaleDB than the patch replaces. Better
    # no build than one that fails at run time.
    code=$(find . -name '*_test.go' -prune -o \( -name '*.go' -o -name '*.sql' \) -exec sed -E 's@(//|--).*@@' {} +)
    features='timescaledb|hypertable|(add|remove|alter)_[a-z_]*(policy|job)\(|[a-z]+_chunks?\(|chunks_detailed_size|continuous_agg|time_bucket_|timescaledb\.|\b(locf|interpolate|histogram|approximate_row_count)\('
    if grep -E "$features" <<< "$code"; then
      echo "These lines use TimescaleDB: extend plain-postgresql.patch." >&2
      exit 1
    fi
    known="time_bucket\((width INTERVAL, ts TIMESTAMPTZ|INTERVAL, TIMESTAMPTZ|('5 minutes'|'1 day'|[$]1::interval), time)\)"
    if sed -E "s/$known//g" <<< "$code" | grep time_bucket; then
      echo "Check that time_bucket in plain-postgresql.patch covers these calls." >&2
      exit 1
    fi
  '';

  vendorHash = "sha256-PTApCMxBr3vJOg7t1//dTGvvzxGC8g3HrR5Yt/QtlCY=";
  # Go's dependencies do not need the web interface.
  overrideModAttrs.preBuild = null;

  web = buildNpmPackage {
    pname = "freereps-web";
    inherit (finalAttrs) version src;

    __structuredAttrs = true;
    strictDeps = true;

    sourceRoot = "${finalAttrs.src.name}/server/web";
    nodejs = nodejs_26;
    npmDepsHash = "sha256-nMZf43fG5hOUkB9toCsXcvF6W5xtAv1d1fPxkcLVF9I=";

    doCheck = true;
    checkPhase = ''
      runHook preCheck
      npm test
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';
  };

  subPackages = [ "cmd/freereps" ];

  env.CGO_ENABLED = 0;

  ldflags = [
    "-s"
    "-w"
    "-X main.Version=${finalAttrs.version}"
    "-X main.BuildSHA=${finalAttrs.version}"
  ];

  preBuild = ''
    cp -r ${finalAttrs.web} web/dist
  '';

  # Upstream's integration tests are what shows that the patch works, so they
  # run in every build, against a PostgreSQL without TimescaleDB.
  nativeCheckInputs = [
    postgresql_17
    postgresqlTestHook
  ];
  checkFlags = [
    "-v"
    "-tags=integration"
  ];
  preCheck = ''
    unset subPackages
    export FREEREPS_TEST_DSN="postgres://test_user@/test_db?host=$NIX_BUILD_TOP/run/postgresql&sslmode=disable"
  '';

  postInstall = ''
    mkdir -p $out/share/freereps
    cp -r migrations $out/share/freereps
  '';

  passthru = {
    # In nixpkgs: tests = { inherit (nixosTests) freereps; };
    tests = {
      nixos = testers.runNixOSTest {
        imports = [ ./test.nix ];
        nodes.machine.services.freereps.package = finalAttrs.finalPackage;
      };

      # The replacement of time_bucket against the original.
      time-bucket =
        runCommand "freereps-time-bucket"
          {
            nativeBuildInputs = [
              (postgresql_17.withPackages (p: [ p.timescaledb-apache ]))
              postgresqlTestHook
            ];
            postgresqlExtraSettings = "shared_preload_libraries = 'timescaledb'";
            postgresqlTestUserOptions = "LOGIN SUPERUSER";
          }
          ''
            runHook preCheck
            {
              echo 'CREATE EXTENSION timescaledb; CREATE SCHEMA shim; SET search_path = shim, public;'
              sed -n '/^CREATE FUNCTION time_bucket/,/;$/p' \
                ${finalAttrs.finalPackage}/share/freereps/migrations/000001_init.up.sql |
                sed 's/FUNCTION time_bucket/FUNCTION shim.time_bucket/'
              cat ${./time-bucket.sql}
            } > test.sql
            psql --set ON_ERROR_STOP=1 --file test.sql | tee $out
            runHook postCheck
          '';
    };
    updateScript = nix-update-script {
      extraArgs = [
        "--subpackage"
        "web"
        # The app has releases of its own, app/v1.0.0.
        "--version-regex"
        "^([0-9.]+)$"
      ];
    };
  };

  meta = {
    description = "Self-hosted server for Apple Health and training data, patched to run on PostgreSQL without TimescaleDB";
    homepage = "https://github.com/meltforce/FreeReps";
    changelog = "https://github.com/meltforce/FreeReps/releases/tag/${finalAttrs.version}";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ arunoruto ];
    mainProgram = "freereps";
    platforms = lib.platforms.linux;
  };
})
