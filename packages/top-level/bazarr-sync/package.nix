{
  lib,
  buildGoModule,
  fetchFromGitHub,
  nix-update-script,
}:
buildGoModule (finalAttrs: {
  pname = "bazarr-sync";
  version = "1.0";

  strictDeps = true;
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "ajmandourah";
    repo = "bazarr-sync";
    tag = "v${finalAttrs.version}";
    hash = "sha256-rlEVBXg97BL2R4eOW0nMp57850vwYi3dRr6xLEuOn9c=";
  };

  vendorHash = "sha256-czPB60aqPF8/KG+XPCHvPTaxd92RgJGbdfnNHIr+Xmk=";

  subPackages = [ "cmd/bazarr-sync" ];

  # Upstream derives the API endpoint from the scheme and host alone
  # (`scheme://host/api/`), discarding whatever path `bazarr_url` carried. That
  # only reaches a bazarr served from the root of its host: one behind a base
  # url answers the API under that prefix, and the unprefixed `/api/` merely
  # redirects. `JoinPath` keeps the path, and still yields the same endpoint
  # for a url without one.
  postPatch = ''
    substituteInPlace internal/config/config.go \
      --replace-fail \
        'c.ApiUrl = parsedUrl.Scheme + "://" + parsedUrl.Host + "/api/"' \
        'c.ApiUrl = parsedUrl.JoinPath("api").String() + "/"'
  '';

  ldflags = [
    "-s"
    "-w"
  ];

  passthru.updateScript = nix-update-script {
    extraArgs = [
      "--version-regex"
      "^v([0-9.]+)$"
    ];
  };

  meta = {
    homepage = "https://github.com/ajmandourah/bazarr-sync";
    changelog = "${finalAttrs.meta.homepage}/releases/tag/v${finalAttrs.version}";
    description = "Bulk sync your subtitles via Bazarr";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ arunoruto ];
    mainProgram = "bazarr-sync";
  };
})
