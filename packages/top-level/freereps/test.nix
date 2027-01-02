{ lib, ... }:
{
  name = "freereps";
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  nodes.machine = {
    imports = [ ../../../modules/nixos/services/freereps/module.nix ];

    virtualisation.memorySize = 1536;
    time.timeZone = "Europe/Berlin";

    services.freereps = {
      enable = true;
      backup.directory = "/srv/freereps-backup";
      settings.auth = {
        base_url = "https://machine.example.com:8080";
        methods = [ "password" ];
        trusted_proxies = [ "127.0.0.1" ];
      };
    };
  };

  testScript = ''
    import json
    import shlex

    url = "http://127.0.0.1:8080"
    password = "only-for-this-test"

    # Made-up values: two in the same week of two months, one in the week before.
    weights = {
        "2027-01-30 08:00:00 +0100": 80,
        "2027-02-01 08:00:00 +0100": 70,
        "2027-02-07 08:00:00 +0100": 72,
    }
    payload = {
        "data": {
            "metrics": [
                {
                    "name": "weight_body_mass",
                    "units": "kg",
                    "data": [{"date": d, "qty": q} for d, q in weights.items()],
                }
            ]
        }
    }


    def curl(path, *args):
        return shlex.join(["curl", "--silent", "--show-error", *args, url + path])


    def status(path, *args):
        return machine.succeed(
            curl(path, "--output", "/dev/null", "--write-out", "%{http_code}", *args)
        ).strip()


    def api(path, *args):
        return json.loads(machine.succeed(curl(path, "--fail-with-body", *bearer(api_token), *args)))


    def bearer(token):
        return ["--header", f"Authorization: Bearer {token}"]


    def token(scope):
        return machine.succeed(
            f"freereps-auth create-token --user alice --name {scope} --scope {scope}"
        ).strip()


    def rpc(token, method, params, *args):
        request = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
        return machine.succeed(
            curl(
                "/mcp", "--fail-with-body", *bearer(token),
                "--header", "Accept: application/json, text/event-stream",
                "--json", json.dumps(request), *args,
            )
        )


    def mcp(token, tool, **arguments):
        client = {
            "protocolVersion": "2025-06-18",
            "capabilities": {},
            "clientInfo": {"name": "test", "version": "1"},
        }
        headers = rpc(token, "initialize", client, "--dump-header", "-", "--output", "/dev/null")
        session = next(x for x in headers.splitlines() if x.lower().startswith("mcp-session-id:"))
        reply = rpc(token, "tools/call", {"name": tool, "arguments": arguments}, "--header", session)
        line = next(x for x in reply.splitlines() if x.removeprefix("data: ").startswith("{"))
        result = json.loads(line.removeprefix("data: "))["result"]
        assert not result.get("isError"), result
        return json.dumps(result)


    def series(agg):
        points = api(
            f"/api/v1/timeseries?metric=weight_body_mass&start=2027-01-01&end=2027-03-01&agg={agg}"
        )
        return [(p["time"][:10], p["avg"]) for p in points]


    def sql(query):
        return machine.succeed(
            shlex.join(["sudo", "-u", "postgres", "psql", "-tA", "freereps", "-c", query])
        ).strip()


    def wait():
        machine.wait_for_unit("freereps.service")
        machine.wait_until_succeeds(f"curl --fail --silent {url}/healthz", timeout=60)


    wait()

    with subtest("runs on a PostgreSQL without TimescaleDB"):
        assert sql("SELECT string_agg(extname, ',') FROM pg_extension") == "plpgsql"

    with subtest("listens on loopback only"):
        machine.succeed("ss -Hltn 'sport = :8080' | grep -F 127.0.0.1:8080")
        machine.fail("ss -Hltn 'sport = :8080' | grep -vF 127.0.0.1:8080")

    with subtest("does not pin the host name to HTTPS"):
        machine.fail(
            f"curl --silent --head --header 'Host: machine.example.com' --header 'X-Forwarded-Proto: https' {url}/"
            " | grep -i strict-transport-security"
        )

    with subtest("serves the web interface"):
        assert "<div id=\"root\">" in machine.succeed(curl("/", "--fail"))

    with subtest("refuses requests without a token"):
        assert status("/api/v1/metrics/latest") == "401"
        assert status("/api/v1/ingest/", "--json", json.dumps(payload)) == "401"
        assert status("/mcp", "--json", "{}") == "401"
        assert status("/api/v1/metrics/latest", *bearer("freereps_pat_wrong")) == "401"

    with subtest("creates a user and tokens"):
        machine.succeed(f"echo {password} | freereps-auth create-user --admin alice")
        api_token = token("api")
        mcp_token = token("mcp")
        assert api("/api/v1/me")["auth_enabled"]
        # Neither token opens the door of the other.
        assert status("/mcp", *bearer(api_token), "--json", "{}") in ("401", "403")
        assert status("/api/v1/me", *bearer(mcp_token)) in ("401", "403")

    with subtest("signs in with the password only"):
        login = ["--header", "Origin: https://machine.example.com:8080", "--json"]
        assert status("/auth/login", *login, json.dumps({"username": "alice", "password": "wrong-password"})) == "401"
        assert status("/auth/login", *login, json.dumps({"username": "alice", "password": password})) in ("200", "204")

    with subtest("takes values like the phone sends them"):
        api("/api/v1/ingest/", "--header", "X-FreeReps-Client: freereps-ios", "--json", json.dumps(payload))
        assert sql("SELECT count(*) FROM health_metrics WHERE client = 'freereps_ios'") == "3"
        # Sending them again does not store them twice.
        api("/api/v1/ingest/", "--header", "X-FreeReps-Client: freereps-ios", "--json", json.dumps(payload))
        assert sql("SELECT count(*) FROM health_metrics") == "3"

    with subtest("charts them by day, week and month"):
        assert series("daily") == [("2027-01-30", 80), ("2027-02-01", 70), ("2027-02-07", 72)], series("daily")
        assert series("weekly") == [("2027-01-25", 80), ("2027-02-01", 71)], series("weekly")
        assert series("monthly") == [("2027-01-01", 80), ("2027-02-01", 71)], series("monthly")

    with subtest("agents read them through MCP"):
        found = mcp(
            mcp_token, "get_health_metrics",
            metric="weight_body_mass", start="2027-01-01", end="2027-03-01", bucket="1 month",
        )
        assert "71" in found and "80" in found, found

    with subtest("keeps everything over a restart"):
        machine.systemctl("restart freereps.service")
        wait()
        assert len(series("daily")) == 3

    with subtest("the backup can be restored"):
        machine.succeed("systemctl start freereps-backup.service")
        assert machine.succeed("stat -c '%U %a' /srv/freereps-backup").strip() == "freereps 700"
        assert machine.succeed("stat -c '%U %a' /srv/freereps-backup/freereps.dump").strip() == "freereps 600"
        machine.succeed("systemctl list-timers --all | grep freereps-backup.timer")
        machine.systemctl("stop freereps.service")
        machine.succeed(
            "sudo -u postgres dropdb freereps",
            "sudo -u postgres createdb --owner freereps freereps",
            "sudo -u freereps pg_restore --exit-on-error --dbname freereps /srv/freereps-backup/freereps.dump",
        )
        machine.systemctl("start freereps.service")
        wait()
        assert series("weekly") == [("2027-01-25", 80), ("2027-02-01", 71)]

    print(machine.succeed("systemctl show freereps.service --property MemoryCurrent,MemoryPeak; free -m; systemd-analyze security freereps.service | tail -1"))
  '';
}
