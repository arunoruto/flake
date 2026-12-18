{
  lib,
  pkgs,
  config,
  ...
}:
let
  claude-code = pkgs.unstable.claude-code;

  # Interpreters that plugins installed in the app call by bare name: Claude
  # Code gives plugins no runtime of its own, so they come from the wrapper's
  # PATH. Only the plugins in ai.claudePlugins count, so a plugin dropped
  # from that list takes its runtime with it.
  pluginRuntimes = {
    # Commands, session hooks and the app-server broker are .mjs scripts.
    # Pointless without Codex, which hosts outside development lack.
    "codex@openai-codex" = lib.optional (config.programs.codex.package != null) pkgs.nodejs;
    # The MCP server is a TypeScript file; bun installs its deps and runs it.
    "telegram@claude-plugins-official" = [ pkgs.bun ];
  };
  runtimes = lib.unique (
    lib.concatMap (plugin: pluginRuntimes.${plugin} or [ ]) config.ai.claudePlugins
  );
in
{
  options.ai.claudePlugins = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    example = [ "telegram@claude-plugins-official" ];
    description = ''
      Claude Code plugins installed in the app on this host. Nix does not
      install them; it puts the interpreters they call (node, bun) on Claude
      Code's PATH. Every host gets the shared list in plugins.nix; a host
      appends the plugins only it uses.
    '';
  };

  config = lib.mkIf config.programs.claude-code.enable {
    # A definition, not the option default, so a host's list adds to it.
    ai.claudePlugins = (import ./plugins.nix).claude.plugins;

    programs.claude-code = {
      # Suffixed, so a project's own node or bun still wins.
      package =
        if runtimes == [ ] then
          claude-code
        else
          pkgs.symlinkJoin {
            inherit (claude-code) pname version meta;
            paths = [ claude-code ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              rm $out/bin/claude
              makeWrapper ${lib.getExe claude-code} $out/bin/claude \
                --suffix PATH : ${lib.makeBinPath runtimes}
            '';
          };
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
