# Reference list of the Claude Code and Codex plugins, not imported anywhere.
# Plugins are installed in the apps and synced by the accounts; this file
# records the intended set so the tools can be compared (docs/architecture.md,
# "Plugins and skills: where each copy lives").
{
  claude = {
    marketplaces = {
      academic-research-skills = "Imbad0202/academic-research-skills";
      blowfish = "nunocoracao/blowfish";
      egm = "google/elephant-goldfish-model";
      linkedin-skills = "sergebulaev/linkedin-skills";
    };
    # academic-research-skills and blowfish are enabled per project.
    plugins = [
      "egm@egm"
      "pyright-lsp@claude-plugins-official"
      "rust-analyzer-lsp@claude-plugins-official"
      "telegram@claude-plugins-official"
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
