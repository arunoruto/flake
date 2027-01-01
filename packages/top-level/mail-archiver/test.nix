{ lib, ... }:
{
  name = "mail-archiver";
  meta.maintainers = with lib.maintainers; [ arunoruto ];

  nodes.machine =
    { config, ... }:
    {
      imports = [ ../../../modules/nixos/services/mail-archiver/module.nix ];

      virtualisation.memorySize = 2048;

      # Test only: this ends up in the Nix store, which real secrets must not.
      environment.etc."mail-archiver.env" = {
        text = ''
          Authentication__Password=First-Password-1
          Security__CredentialEncryptionKey=MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=
        '';
        mode = "0400";
      };

      services.mail-archiver = {
        enable = true;
        environmentFile = "/etc/mail-archiver.env";
        database.directory = "/srv/mail-database";
        settings.Mcp.Enabled = true;
      };

      # The mailbox to archive.
      users.users.alice = {
        isNormalUser = true;
        password = "mailbox-password";
      };
      services.dovecot2 = {
        enable = true;
        enablePAM = true;
        settings = {
          dovecot_config_version = config.services.dovecot2.package.version;
          dovecot_storage_version = config.services.dovecot2.package.version;
          protocols = [ "imap" ];
          mail_driver = "maildir";
          mail_path = "~/Maildir";
          auth_allow_cleartext = true;
        };
      };
    };

  testScript = ''
    import json
    import re
    import shlex

    url = "http://127.0.0.1:5000"
    mail = "\r\n".join([
        "From: Power Company <bill@example.com>",
        "To: alice@example.com",
        "Subject: Your new bill",
        "Date: Mon, 04 Jan 2027 10:00:00 +0000",
        "Message-ID: <bill-1@example.com>",
        "",
        "Please pay 42 euros by Friday.",
        "",
    ])


    def find(pattern, text):
        match = re.search(pattern, text, re.M)
        assert match, f"{pattern} not found in: {text}"
        return match[1]


    def curl(path, *args):
        return machine.succeed(
            "curl --fail --silent --show-error --location --cookie /tmp/jar --cookie-jar /tmp/jar "
            + shlex.join([*args, url + path])
        )


    def submit(page, **fields):
        token = find(r'name="__RequestVerificationToken"[^>]*value="([^"]+)"', curl(page))
        data = {"__RequestVerificationToken": token, **fields}
        return curl(page, *[arg for k, v in data.items() for arg in ("--data-urlencode", f"{k}={v}")])


    def mcp(key, tool, **arguments):
        request = {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": {"name": tool, "arguments": arguments},
        }
        reply = machine.succeed(
            shlex.join([
                "curl", "--fail-with-body", "--silent", "--show-error",
                "--header", f"Authorization: Bearer {key}",
                "--header", "Accept: application/json, text/event-stream",
                "--json", json.dumps(request), url + "/mcp",
            ])
        )
        result = json.loads(find(r"^(?:data: )?(\{.*)$", reply))["result"]
        assert not result.get("isError"), result
        return json.dumps(result)


    def sql(query):
        return machine.succeed(
            shlex.join(["sudo", "-u", "postgres", "psql", "-tA", "mail-archiver", "-c", query])
        ).strip()


    machine.wait_for_unit("mail-archiver.service")
    machine.wait_until_succeeds(f"curl --fail --silent --location {url}/")

    with subtest("listens on loopback only"):
        machine.succeed("ss -Hltn 'sport = :5000' | grep -F 127.0.0.1:5000")
        machine.fail("ss -Hltn 'sport = :5000' | grep -vF 127.0.0.1:5000")

    with subtest("does not pin the host name to HTTPS"):
        machine.fail(
            f"curl --silent --head --header 'Host: mail.example.com' --header 'X-Forwarded-Proto: https' {url}/Auth/Login"
            " | grep -i strict-transport-security"
        )

    with subtest("serves its style sheets, keeps its files private"):
        curl(find(r'href="(/[^"]+\.css[^"]*)"', curl("/Auth/Login")))
        assert machine.succeed("stat -c '%U %a' /var/lib/mail-archiver").strip() == "mail-archiver 700"

    with subtest("the database is in its own directory"):
        machine.succeed("ls -d /srv/mail-database/PG_*/*")
        assert sql("SELECT pg_tablespace_location(dattablespace) FROM pg_database WHERE datname = current_database()") == "/srv/mail-database"

    with subtest("the first password has to be changed"):
        submit("/Auth/Login", Username="admin", Password="First-Password-1")
        submit(
            "/Users/ChangePassword",
            currentPassword="First-Password-1",
            newPassword="Second-Password-2",
            confirmNewPassword="Second-Password-2",
        )

    with subtest("archives a mailbox"):
        machine.wait_for_unit("dovecot.service")
        machine.succeed(
            "sudo -u alice mkdir -p /home/alice/Maildir/{cur,new,tmp}",
            f"printf %s {shlex.quote(mail)} | sudo -u alice tee /home/alice/Maildir/new/1.test >/dev/null",
        )
        submit(
            "/MailAccounts/Create",
            Name="Alice",
            EmailAddress="alice@example.com",
            Provider="IMAP",
            ImapServer="127.0.0.1",
            ImapPort="143",
            Username="alice",
            Password="mailbox-password",
            UseSSL="false",
            IsEnabled="true",
        )
        stored = sql('SELECT "Password" FROM mail_archiver."MailAccounts"')
        assert stored and "mailbox-password" not in stored, "the mailbox password is not encrypted"

        machine.systemctl("restart mail-archiver.service")
        machine.wait_until_succeeds(f"curl --fail --silent --location {url}/")
        for _ in range(60):
            if sql('SELECT count(*) FROM mail_archiver."ArchivedEmails"') == "1":
                break
            machine.sleep(2)
        else:
            raise Exception("the mail was not archived")

    with subtest("leaves the mailbox as it was"):
        machine.succeed("ls /home/alice/Maildir/{new,cur} | grep -F 1.test")
        machine.fail("ls /home/alice/Maildir/cur | grep -E ':2,.*S'")

    with subtest("agents find and read the mail through MCP, with a key only"):
        machine.fail(f"curl --fail --silent --json '{{}}' {url}/mcp")
        key = find(r"(ma_[A-Za-z0-9_-]{43})", submit("/ApiKeys/Create", Name="agent"))
        found = mcp(key, "search_emails", q="bill")
        assert "Your new bill" in found, found
        email = sql('SELECT "Id" FROM mail_archiver."ArchivedEmails"')
        assert "42 euros" in mcp(key, "get_email", id=int(email))
  '';
}
