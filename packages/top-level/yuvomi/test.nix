{ lib, ... }:
{
  name = "yuvomi";
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  nodes.machine = {
    imports = [ ../../../modules/nixos/services/yuvomi/module.nix ];

    # Test only: this ends up in the Nix store, which a real secret must not.
    environment.etc."yuvomi-session-secret" = {
      text = "0123456789abcdef0123456789abcdef0123456789abcdef";
      mode = "0400";
    };
    environment.etc."yuvomi.env" = {
      text = "LOG_LEVEL=debug";
      mode = "0400";
    };

    services.yuvomi = {
      enable = true;
      environment = {
        DOCUMENT_STORAGE_LOCAL_ENABLED = true;
        LOG_LEVEL = "warn";
      };
      environmentFile = "/etc/yuvomi.env";
      secretFiles.SESSION_SECRET = "/etc/yuvomi-session-secret";
    };
  };

  testScript = ''
    import json

    url = "http://127.0.0.1:3000"
    state = "/var/lib/yuvomi"

    machine.wait_for_unit("yuvomi.service")
    machine.wait_until_succeeds(f"curl --fail --silent {url}/readyz")

    with subtest("serves the frontend and the API"):
        machine.succeed(f"curl --fail --silent {url}/ | grep --ignore-case '<!doctype html>'")
        version = json.loads(machine.succeed(f"curl --fail --silent {url}/api/v1/version"))
        assert version["setup_required"], version

    with subtest("listens on loopback only"):
        machine.succeed("ss -Hltn 'sport = :3000' | grep -F 127.0.0.1:3000")
        machine.fail("ss -Hltn 'sport = :3000' | grep -vF 127.0.0.1:3000")

    with subtest("takes the session secret from the credential, generates the database key"):
        machine.fail(f"test -e {state}/.secrets/SESSION_SECRET")
        machine.succeed(f"test -s {state}/.secrets/DB_ENCRYPTION_KEY")

    with subtest("the environment file takes precedence, null variables are not set"):
        pid = machine.succeed("systemctl show --property MainPID --value yuvomi.service").strip()
        env = machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ").splitlines()
        assert "LOG_LEVEL=debug" in env, env
        assert not any(line.startswith("OIDC_ISSUER=") for line in env), env

    with subtest("the database is encrypted and private"):
        machine.fail(f"head -c 15 {state}/yuvomi.db | grep -aF 'SQLite format 3'")
        assert machine.succeed(f"stat -c '%U %a' {state}").strip() == "yuvomi 700"

    with subtest("the first account can be created and survives a restart"):
        account = json.dumps({
            "username": "admin",
            "display_name": "Admin",
            "password": "correct-horse-battery-staple",
        })
        machine.succeed(
            f"curl --fail-with-body --silent --json '{account}' {url}/api/v1/auth/setup"
        )
        machine.systemctl("restart yuvomi.service")
        machine.wait_until_succeeds(f"curl --fail --silent {url}/readyz")
        version = json.loads(machine.succeed(f"curl --fail --silent {url}/api/v1/version"))
        assert not version["setup_required"], version
  '';
}
