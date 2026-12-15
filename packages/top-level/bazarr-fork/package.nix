{
  lib,
  bazarr,
  fetchFromGitHub,
}:
# nixpkgs' bazarr built from our fork, to run its sync engines (alass) on a
# live instance before they go upstream. The fork follows upstream's
# development branch, which migrates the database past the last release:
# snapshot the data before switching to it, and restore that to go back.
bazarr.overrideAttrs (
  finalAttrs: prevAttrs: {
    version = "1.6.2-unstable-2026-11-26";

    strictDeps = true;
    __structuredAttrs = true;

    src = fetchFromGitHub {
      owner = "arunoruto";
      repo = "bazarr";
      rev = "6192a8114fcf6eaee94fa0f0250e61314649c47c";
      hash = "sha256-TxNrA64OAfY8qCRUFGYpK58jMZMMue/s8nuS5bfUaFU=";
    };

    # nixpkgs backports upstream's security fixes onto the release
    # (CVE-2026-130156, GHSA-cf4p-fcvr-78pp). The fork's base on development
    # already has all five fix commits (upstream, 2026-10-12), reworked since,
    # so the backports no longer apply. Check this again when bumping `rev`.
    patches = [ ];

    # The frontend builds from the same source; its npm dependencies differ
    # from the release's, so they need their own hash.
    passthru = prevAttrs.passthru // {
      frontend = prevAttrs.passthru.frontend.overrideAttrs (prevFrontend: {
        npmDeps = prevFrontend.npmDeps.overrideAttrs {
          outputHash = "sha256-inCqUS7G7AJecguKyh77x9B1cMQsLfVIQELOj36kDCY=";
        };
      });
    };

    meta = prevAttrs.meta // {
      homepage = "https://github.com/arunoruto/bazarr";
      description = "Subtitle manager for Sonarr and Radarr, built from our fork";
    };
  }
)
