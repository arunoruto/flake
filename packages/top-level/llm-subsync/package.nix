{
  lib,
  python3Packages,
  ffmpeg-headless,
}:
python3Packages.buildPythonApplication {
  pname = "llm-subsync";
  version = "0.1.0";
  pyproject = false;

  strictDeps = true;
  __structuredAttrs = true;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (f: f.hasExt "py") ./.;
  };

  dependencies = with python3Packages; [
    anthropic
    pysubs2
    requests
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 llm_subsync.py $out/bin/llm-subsync
    runHook postInstall
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    python test_llm_subsync.py
    runHook postCheck
  '';

  makeWrapperArgs = [
    "--prefix"
    "PATH"
    ":"
    (lib.makeBinPath [ ffmpeg-headless ])
  ];

  meta = {
    description = "Re-time an external subtitle against an embedded track, matched by an LLM";
    license = lib.licenses.mit;
    mainProgram = "llm-subsync";
  };
}
