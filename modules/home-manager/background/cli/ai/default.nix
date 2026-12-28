{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./claude-code.nix
    ./codex.nix
    ./copilot.nix
    ./gemini.nix
    ./mcp.nix
    ./opencode
    ./pi
    ./ponytail.nix
    ./rtk.nix
    ./skills
    ./agents
  ];

  config = lib.mkMerge [
    (lib.mkIf config.hosts.development.enable {
      programs = {
        antigravity-cli.enable = false;
        claude-code.enable = true;
        copilot-cli.enable = false;
        mcp.enable = true;
        opencode.enable = false;
        pi.enable = false;
      };
      home.packages = with pkgs.unstable; [
        # beads
        # goose-cli
      ];
    })
    (lib.mkIf
      (lib.any (p: config.programs.${p}.enable) [
        "claude-code"
        "codex"
        "opencode"
      ])
      {
        home.packages = [ pkgs.skills ];
      }
    )
    (lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      home.packages = [ pkgs.custom.apfel-llm ];
    })
    {
      programs = {
        claude-code.enable = true;
        codex.enable = true;
        mcp.enable = true;
        # opencode.enable = true;
      };
    }
  ];
}
