# The management web UI is rebuilt from `frontend/` rather than taken from
# the prebuilt copy upstream commits under `mcp_email_server/web_ui/static/`.
# Upstream's `dev/build_frontend.py` stages it the same way: the Vite `dist/`
# plus `THIRD_PARTY_NOTICES.md`. Its manifest check (`--check`) only guards
# that the committed copy matches the sources, so it is not replicated here.
{
  lib,
  python3Packages,
  buildNpmPackage,
  fetchFromGitHub,
  versionCheckHook,
  nix-update-script,
}:
let
  # Two dependencies are pinned below nixpkgs, to what upstream's uv.lock
  # resolves. Nothing else in the closure depends on either, so they are
  # overridden for this package alone: pinning typer set-wide rebuilds fastapi
  # and sse-starlette, whose test suites reject the older typer.

  # Upstream pins `mcp<2`; nixpkgs carries only 2.x, where the FastMCP API
  # this server is written against is gone (`mcp.server.fastmcp` is a stub
  # that raises). The 2.x test suite and its inputs do not fit 1.x, so only
  # the import check runs; this package's own tests exercise the SDK.
  mcp = python3Packages.mcp.overridePythonAttrs (old: {
    version = "1.30.0";
    src = old.src.override {
      tag = "v1.30.0";
      hash = "sha256-EkmTqsK+vBJcURuwFkhtNJMFgtzgw/7Cd+Fpav4P/ko=";
    };
    dependencies =
      with python3Packages;
      [
        anyio
        httpx
        httpx-sse
        jsonschema
        pydantic
        pydantic-settings
        pyjwt
        python-multipart
        sse-starlette
        starlette
        typing-extensions
        typing-inspection
        uvicorn
      ]
      ++ pyjwt.optional-dependencies.crypto;
    doCheck = false;
  });

  # nixpkgs' typer (0.27) vendors its own click (`typer._click`); cli.py reads
  # the current context and catches Exit through the real `click`: against a
  # vendoring typer `--json` output is silently dropped and plugin_stdio's
  # exit handling misses. Stay on a typer that still uses click.
  typer = python3Packages.typer.overridePythonAttrs {
    version = "0.19.2";
    src = fetchFromGitHub {
      owner = "fastapi";
      repo = "typer";
      tag = "0.19.2";
      hash = "sha256-mMsOEI4FpLkLkpjxjnUdmKdWD65Zx3Z1+L+XsS79k44=";
    };
    postPatch = "";
    dependencies = with python3Packages; [
      click
      rich
      shellingham
      typing-extensions
    ];
    doCheck = false;
  };
in
python3Packages.buildPythonApplication (finalAttrs: {
  pname = "mcp-email-server";
  version = "1.20.3";
  pyproject = true;

  strictDeps = true;
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "Wh1isper";
    repo = "mcp-email-server";
    tag = finalAttrs.version;
    hash = "sha256-ACVgD3uVSvvIOuoXH73Ji2YzORElhSbipO4krW4fB0c=";
  };

  webui = buildNpmPackage {
    pname = "${finalAttrs.pname}-webui";
    inherit (finalAttrs) version src;

    sourceRoot = "${finalAttrs.src.name}/frontend";

    npmDepsHash = "sha256-uJSDW/+3fhJ3GHXfRhe6SekF7Vz+vDj/3+LPbz2CMf0=";

    installPhase = ''
      runHook preInstall
      cp -r dist $out
      install -Dm644 THIRD_PARTY_NOTICES.md -t $out
      runHook postInstall
    '';
  };

  # The tagged tree says 0.0.1: upstream stamps the release version into
  # pyproject.toml, uv.lock and server.json only in its release workflow.
  postPatch = ''
    python dev/set_release_version.py ${finalAttrs.version}

    rm -r mcp_email_server/web_ui/static
    cp -r ${finalAttrs.webui} mcp_email_server/web_ui/static
    chmod -R u+w mcp_email_server/web_ui/static
  '';

  build-system = with python3Packages; [ hatchling ];

  # `mcp` and `typer` resolve to the pins above (let shadows `with`). mcp's
  # `cli` extra is left out: it only feeds the SDK's own `mcp` dev command and
  # would pull nixpkgs' typer in next to the pinned one.
  dependencies = with python3Packages; [
    aioimaplib
    aiosmtplib
    anyio
    beautifulsoup4
    click
    filelock
    jinja2
    keyring
    loguru
    mcp
    pydantic
    pydantic-settings
    starlette
    tomli-w
    typer
    uvicorn
  ];

  pythonImportsCheck = [ "mcp_email_server" ];

  nativeCheckInputs = with python3Packages; [
    pytestCheckHook
    pytest-asyncio
  ];

  disabledTestPaths = [
    # Maintainer checks of the mkdocs site and of the release wheel/sdist
    # (including the committed UI assets this package rebuilds).
    "tests/test_docs.py"
    "tests/test_packaging.py"

    # The rest is the sandbox, not the code: every on-disk store (bootstrap
    # file, managed catalog, metadata index, attachment downloads) refuses a
    # path with an ancestor owned by anyone but root or the current user, and
    # inside the build sandbox `/` is owned by the unmapped host root (65534).
    # These files test little else.
    "tests/test_bootstrap.py"
    "tests/test_managed_catalog.py"
    "tests/test_managed_cli.py"
    "tests/test_managed_runtime_and_fences.py"
    "tests/test_metadata_index.py"
  ];

  disabledTests = [
    # Same sandbox `/` ownership check, in otherwise passing files.
    "test_combined_bootstrap_fields_migrate_to_sidecar_on_legacy_store"
    "test_legacy_reset_preserves_recorded_managed_selection"
    "test_missing_reset_leaves_parent_ready_for_secure_managed_initialization"
    "test_settings_store_preserves_explicit_revisioned_no_selection"
    "test_connection_classifies_real_catalog_without_smtp_before_secret_resolution"
    "test_guarded_import_cutover_"
    "test_policy_only_legacy_source_requires_explicit_import"
    "test_sqlite_resume_reads_preserve_epoch_and_coverage"
    "test_managed_roundtrip_nullable_override_reset"
    "test_migration_preserves_full_default_inheritance_and_existing_rows"
    "test_v5_migration_failure_rolls_back_source_schema_and_can_retry"
    "test_local_to_search_repairs_old_sqlite_rows"
    "test_local_to_search_survives_sqlite_reopen_and_incremental_refresh"
    "test_legacy_protocol_opt_in_import_preview_and_apply"
    "test_v5_migration_defaults_off_and_preserves_rows"
    "test_v6_migration_failure_rolls_back_and_retries"
    "test_artifact_writer_"
    "test_create_account_persists_mutation_grants_and_drafts_mailbox"
    "test_ui_freezes_running_selection_during_unavailable_catalog_recovery"

    # Spawn `mcp-email-server` from next to `sys.executable`, i.e. a venv
    # layout; here the interpreter and the entry point live in separate paths.
    "test_raw_stdio_"
    "test_plugin_stdio_startup_failure_is_bounded_without_traceback"
  ];

  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckProgramArg = "--version";

  passthru.updateScript = nix-update-script {
    extraArgs = [
      "--subpackage"
      "webui"
    ];
  };

  meta = {
    homepage = "https://github.com/Wh1isper/mcp-email-server";
    changelog = "${finalAttrs.meta.homepage}/releases/tag/${finalAttrs.version}";
    description = "Multi-account MCP server for reading, searching, organizing and sending email over IMAP and SMTP";
    license = lib.licenses.bsd3;
    maintainers = with lib.maintainers; [ arunoruto ];
    mainProgram = "mcp-email-server";
  };
})
