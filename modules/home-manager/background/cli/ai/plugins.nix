# Reference list of the Claude Code and Codex plugins. Plugins are installed in
# the apps and synced by the accounts; this file records the intended set so the
# tools can be compared (docs/architecture.md, "Plugins and skills: where each
# copy lives"). claude.plugins are the ones on every host: claude-code.nix adds
# them to ai.claudePlugins, which puts the runtimes they call (node, bun) on
# Claude Code's PATH. Plugins used on one host only are appended to
# ai.claudePlugins in that host's configuration.nix instead.
{
  claude = {
    marketplaces = {
      academic-research-skills = "Imbad0202/academic-research-skills";
      blowfish = "nunocoracao/blowfish";
      egm = "google/elephant-goldfish-model";
      linkedin-skills = "sergebulaev/linkedin-skills";
      openai-codex = "openai/codex-plugin-cc";
    };
    # academic-research-skills and blowfish are enabled per project.
    plugins = [
      # Hands reviews and tasks to Codex.
      "codex@openai-codex"
      "egm@egm"
      "pyright-lsp@claude-plugins-official"
      "rust-analyzer-lsp@claude-plugins-official"
    ];
  };

  codex = {
    marketplaces = {
      ars-codex = "https://github.com/Imbad0202/academic-research-skills-codex.git";
      egm = "https://github.com/google/elephant-goldfish-model.git";
    };
    plugins = [
      "ars-codex@ars-codex"
      "egm@egm"
    ];
  };
}
