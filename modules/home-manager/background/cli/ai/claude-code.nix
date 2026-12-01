{
  lib,
  pkgs,
  config,
  ...
}:
let
  # Merged into Claude Code's own settings.json, which it keeps writing to
  # (model, effort), so it can't be a Home Manager link. Nix decides what is
  # declared; installing and updating stay manual. Claude Code does not clone a
  # declared marketplace on its own: the first time, `claude plugin marketplace
  # add <owner/repo>` + `claude plugin install <id>`; later,
  # `claude plugin marketplace update`.
  plugins = (pkgs.formats.json { }).generate "claude-plugins.json" {
    extraKnownMarketplaces =
      lib.mapAttrs
        (_: repo: {
          source = {
            source = "github";
            inherit repo;
          };
        })
        {
          academic-research-skills = "Imbad0202/academic-research-skills";
          blowfish = "nunocoracao/blowfish";
          egm = "google/elephant-goldfish-model";
          linkedin-skills = "sergebulaev/linkedin-skills";
        };
    # academic-research-skills stays enabled per project, in each project's own settings.
    enabledPlugins = lib.genAttrs [
      "egm@egm"
      "pyright-lsp@claude-plugins-official"
      "rust-analyzer-lsp@claude-plugins-official"
      "telegram@claude-plugins-official"
    ] (_: true);
  };
  settings = "${config.programs.claude-code.configDir}/settings.json";
in
{
  config = lib.mkIf config.programs.claude-code.enable {
    home.activation.claudePlugins = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ -s "${settings}" ]]; then
        run ${lib.getExe pkgs.yq-go} -i -p json -o json ea 'select(fi == 0) * select(fi == 1)' "${settings}" ${plugins}
      else
        run install -Dm600 ${plugins} "${settings}"
      fi
    '';

    programs.claude-code = {
      package = pkgs.unstable.claude-code;
      # package = pkgs.custom.claude-code;
      # settings = {
      #   general = {
      #     previewFeatures = true;
      #   };
      #   selectedAuthType = "oauth-personal";
      #   mcpServers = config.programs.mcp.servers;
      # };
      # Home Manager's own integration writes `"enabled": false` for servers that are off, which Claude
      # Code ignores and starts them anyway; so only the ones that are on go in.
      enableMcpIntegration = false;
      mcpServers =
        lib.mapAttrs
          (
            name: server:
            lib.hm.mcp.transformMcpServer {
              inherit server;
              exclude = [ "enabled" ];
              extraTransforms = [ (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; }) ];
            }
          )
          (
            lib.filterAttrs (
              _: server: if server.enabled or null != null then server.enabled else !(server.disabled or false)
            ) config.programs.mcp.servers
          );
      agents = config.ai.agentsClaude;
      skills = config.ai.skills;
      rules.commit-attribution = ./commit-attribution.md;

    };
  };
}
