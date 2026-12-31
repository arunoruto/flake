# nix build --impure --expr \
#   '(builtins.getFlake (toString ./.)).nixosConfigurations.sado.pkgs.testers.runNixOSTest ./modules/nixos/services/bichon/test.nix'
{ lib, pkgs, ... }:
{
  name = "bichon";
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  nodes.machine = {
    imports = [ ./module.nix ];

    # Bichon shuts down with less than 1 GiB free, which is the default disk size.
    virtualisation.diskSize = 4096;

    # Test only: this ends up in the Nix store, which a real secret must not.
    environment.etc."bichon-encrypt-password" = {
      text = "0123456789abcdef0123456789abcdef";
      mode = "0400";
    };

    environment.etc."bichon.env" = {
      text = "BICHON_LOG_LEVEL=debug";
      mode = "0400";
    };

    services.bichon = {
      enable = true;
      environment.BICHON_LOG_LEVEL = "warn";
      environmentFile = "/etc/bichon.env";
      package = pkgs.unstable.bichon or pkgs.bichon;
      encryptPasswordFile = "/etc/bichon-encrypt-password";
    };
  };

  testScript = ''
    import json

    url = "http://127.0.0.1:15630"
    state = "/var/lib/bichon"


    def post(path, body):
        return json.loads(
            machine.succeed(f"curl --fail-with-body --silent --json '{json.dumps(body)}' {url}{path}")
        )


    machine.wait_for_unit("bichon.service")
    machine.wait_until_succeeds(f"curl --fail --silent {url}/healthz")

    with subtest("serves the frontend"):
        machine.succeed(f"curl --fail --silent {url}/ | grep --ignore-case '<!doctype html>'")

    with subtest("listens on loopback only"):
        machine.succeed("ss -Hltn 'sport = :15630' | grep -F 127.0.0.1:15630")
        machine.fail("ss -Hltn 'sport = :15630' | grep -vF 127.0.0.1:15630")

    with subtest("the environment file takes precedence, null variables are not set"):
        pid = machine.succeed("systemctl show --property MainPID --value bichon.service").strip()
        env = machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ").splitlines()
        assert "BICHON_LOG_LEVEL=debug" in env, env
        assert not any(line.startswith("BICHON_DATA_DIR=") for line in env), env

    with subtest("the archive is private"):
        assert machine.succeed(f"stat -c '%U %a' {state}").strip() == "bichon 700"

    with subtest("the default password only allows changing it, and that survives a restart"):
        login = {"username": "admin", "password": "admin@bichon"}
        first = post("/api/login", login)
        assert first["must_change_password"] and not first["access_token"], first
        changed = post(
            "/api/auth/password/change",
            {
                "ticket": first["change_ticket"],
                "new_password": "correct-horse-battery-staple",
            },
        )
        assert changed["success"], changed

        machine.systemctl("restart bichon.service")
        machine.wait_until_succeeds(f"curl --fail --silent {url}/healthz")
        assert not post("/api/login", login)["success"]
        again = post("/api/login", login | {"password": "correct-horse-battery-staple"})
        assert again["success"], again
  '';
}
