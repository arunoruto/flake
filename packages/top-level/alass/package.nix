{
  lib,
  rustPlatform,
  fetchFromGitHub,
}:
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "alass";
  version = "2.0.0";

  strictDeps = true;
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "kaegi";
    repo = "alass";
    tag = "v${finalAttrs.version}";
    hash = "sha256-q1IV9TtmznpR7RO75iN0p16nmTja5ADWqFj58EOPWvU=";
  };

  # Upstream's lockfile predates the v2 format: checksums sit in a trailing
  # [metadata] table, which the cargo vendoring can't read. This is the same
  # set of crate versions, rewritten by a current cargo.
  cargoLock.lockFile = ./Cargo.lock;
  postPatch = ''
    cp ${./Cargo.lock} Cargo.lock
  '';

  # Aligning against a video's audio needs ffmpeg on PATH; bazarr only ever
  # hands alass a subtitles reference, so it isn't wrapped in.

  meta = {
    homepage = "https://github.com/kaegi/alass";
    description = "Automatic language-agnostic subtitle synchronization";
    license = lib.licenses.gpl3Only;
    maintainers = with lib.maintainers; [ arunoruto ];
    mainProgram = "alass-cli";
  };
})
