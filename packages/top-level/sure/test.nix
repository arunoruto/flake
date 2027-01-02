{ lib, ... }:
{
  name = "sure";
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  nodes.machine = {
    imports = [ ../../../modules/nixos/services/sure/module.nix ];

    virtualisation = {
      memorySize = 3072;
      cores = 2;
    };

    services.sure = {
      enable = true;
      port = 3011;
      backup.directory = "/srv/backup/sure";
      environment = {
        APP_DOMAIN = "localhost:3011";
        RAILS_ASSUME_SSL = "true";
        MCP_API_TOKEN = "test-token";
        MCP_USER_EMAIL = "alice@example.com";
      };
    };
  };

  testScript = ''
    import json
    import re

    url = "http://127.0.0.1:3011"
    curl = "curl --silent --show-error --fail-with-body --cookie jar --cookie-jar jar"

    machine.wait_for_unit("sure-web.service", timeout=600)
    machine.wait_for_unit("sure-worker.service")
    machine.wait_until_succeeds(f"curl --fail --silent {url}/up", timeout=300)

    with subtest("listens on loopback only"):
        sockets = machine.succeed("ss -ltnH 'sport = :3011'").splitlines()
        assert [line.split()[3] for line in sockets] == ["127.0.0.1:3011"], sockets

    with subtest("sends no HSTS"):
        assert "strict-transport-security" not in machine.succeed(f"curl --silent --head {url}/sessions/new").lower()

    with subtest("the first user can sign up"):
        page = machine.succeed(f"{curl} {url}/registration/new")
        token = re.search(r'name="authenticity_token" value="([^"]+)"', page)
        assert token, page
        # As tailscale serve and a browser send it.
        machine.succeed(
            f"{curl} --output /dev/null {url}/registration"
            " --header 'X-Forwarded-Proto: https' --header 'Origin: https://127.0.0.1:3011'"
            f" --data-urlencode 'authenticity_token={token.group(1)}'"
            " --data-urlencode 'user[email]=alice@example.com'"
            " --data-urlencode 'user[password]=First-Password-1!'"
        )
        query = "sudo -u sure psql --tuples-only --no-align --command"
        assert machine.succeed(f"{query} 'SELECT role FROM users'").strip() == "super_admin"

    with subtest("an assistant can use the MCP server"):
        def mcp(method, params, token="test-token"):
            body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
            return json.loads(machine.succeed(
                f"curl --silent {url}/mcp --header 'Content-Type: application/json'"
                f" --header 'Authorization: Bearer {token}' --data '{body}'"
            ))

        assert mcp("tools/list", {}, "wrong") == {"error": "unauthorized"}
        # The ones that the Hermes module allows, by name.
        wanted = {
            "get_accounts", "get_balance_sheet", "get_categories", "get_holdings",
            "get_income_statement", "get_recurring_transactions", "get_rule_options",
            "get_rules", "get_transactions", "preview_rule",
            "apply_rule", "create_category", "create_rule", "update_transaction",
        }
        missing = wanted - {tool["name"] for tool in mcp("tools/list", {})["result"]["tools"]}
        assert not missing, missing
        period = {"start_date": "2026-01-01", "end_date": "2026-12-31", "group_by": "month"}
        for tool, arguments in [
            ("get_income_statement", period | {"compare_previous_period": True}),
            ("get_recurring_transactions", {"status": "active"}),
            ("get_transactions", {"types": ["expense"], "sort_by": "amount", "page_size": 10}),
        ]:
            result = mcp("tools/call", {"name": tool, "arguments": arguments})["result"]
            assert not result.get("isError") and '"error"' not in result["content"][0]["text"], result

    with subtest("the worker is connected"):
        machine.wait_until_succeeds(
            "redis-cli -s /run/redis-sure/redis.sock scard processes | grep -qx 1", timeout=120
        )
        machine.succeed("systemctl is-active sure-worker.service")

    with subtest("the backup can be restored"):
        machine.succeed("systemctl start sure-backup.service")
        machine.succeed("test $(stat -c %a /srv/backup/sure) = 700")
        machine.succeed("cmp /srv/backup/sure/secrets.env /var/lib/sure/secrets.env")
        machine.succeed(
            "sudo -u postgres createdb --owner sure restored",
            "cat /srv/backup/sure/sure.dump | sudo -u sure pg_restore --no-owner --dbname restored",
        )
        assert machine.succeed(
            "sudo -u postgres psql --tuples-only --no-align --command 'SELECT count(*) FROM users' restored"
        ).strip() == "1"

    with subtest("dumped before upgrades"):
        machine.succeed("systemctl start postgresqlBackup-sure.service")
        machine.succeed("test -s /var/backup/postgresql/sure.sql.gz")

    with subtest("survives a restart"):
        machine.systemctl("restart sure-init.service sure-web.service sure-worker.service")
        machine.wait_until_succeeds(f"curl --fail --silent {url}/up", timeout=300)

    for unit in ["sure-web", "sure-worker", "redis-sure"]:
        print(unit, machine.succeed(f"systemctl show {unit} --property MemoryCurrent --property MemoryPeak"))
    print(machine.succeed("journalctl --no-pager --unit 'sure-*' --priority warning | tail -20"))
  '';
}
