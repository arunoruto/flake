{
  lib,
  _experimental-update-script-combinators,
  buildDotnetModule,
  dotnetCorePackages,
  fetchFromGitHub,
  krb5,
  nix-update-script,
  testers,
}:

buildDotnetModule (finalAttrs: {
  pname = "mail-archiver";
  version = "2612.1";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "s1t5";
    repo = "mail-archiver";
    tag = finalAttrs.version;
    hash = "sha256-/q9ca0wePNmc9ZA4TNdIb8Od9+DuFTZ2oaVycmDjtOY=";
  };

  # HSTS covers every port of a host name, so it would also lock browsers out of
  # plain-HTTP services next to this one. It belongs in the reverse proxy.
  postPatch = ''
    substituteInPlace Program.cs --replace-fail "app.UseHsts();" ""
  '';

  projectFile = "MailArchiver.csproj";
  nugetDeps = ./deps.json;

  dotnet-sdk = dotnetCorePackages.sdk_10_0_1xx;
  dotnet-runtime = dotnetCorePackages.aspnetcore_10_0;

  # MailKit loads libgssapi_krb5 at run time.
  runtimeDeps = [ krb5 ];

  executables = [ "MailArchiver" ];

  passthru = {
    # In nixpkgs: tests = { inherit (nixosTests) mail-archiver; };
    tests.nixos = testers.runNixOSTest {
      imports = [ ./test.nix ];
      nodes.machine.services.mail-archiver.package = finalAttrs.finalPackage;
    };
    updateScript = _experimental-update-script-combinators.sequence [
      (nix-update-script { })
      finalAttrs.passthru.fetch-deps
    ];
  };

  meta = {
    description = "Web application for archiving, searching and exporting emails from multiple accounts";
    homepage = "https://github.com/s1t5/mail-archiver";
    changelog = "https://github.com/s1t5/mail-archiver/releases/tag/${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    maintainers = with lib.maintainers; [ arunoruto ];
    mainProgram = "MailArchiver";
    platforms = lib.platforms.linux;
  };
})
