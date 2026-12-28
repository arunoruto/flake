# Splash (https://github.com/incoai/splash): a local LLM server for Apple
# silicon with an OpenAI- and Anthropic-compatible API.
#
# It comes from its Homebrew tap: the `splash` in nixpkgs is an unrelated
# plotting tool, and the Metal kernels cannot be compiled in the Nix sandbox
# (upstream ships them prebuilt).
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.splash;
in
{
  options.services.splash = {
    enable = lib.mkEnableOption "Splash, a local LLM server for Apple silicon";

    model = lib.mkOption {
      type = lib.types.str;
      example = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M";
      description = ''
        The model to serve: a Hugging Face `OWNER/REPO`, or `OWNER/REPO:VARIANT`
        for a GGUF. The first start downloads it, with its matching draft model.
      '';
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = ''
        The address to listen on. Splash has no authentication unless it is
        given an API key, and a key in `extraArgs` is readable in the Nix store.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8000;
      description = "The port to listen on.";
    };

    tailnetNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "myhost"
        "myhost.my-tailnet.ts.net"
        "100.64.0.1"
      ];
      description = ''
        This machine's names on the tailnet, and its tailnet IP address if
        clients use that: Splash refuses any it is not told about. When set, the
        Tailscale app forwards `port` to Splash. The local network still cannot
        connect, but every device the tailnet's access rules let through can,
        without a password.
      '';
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "--max-memory"
        "20G"
      ];
      description = "Extra arguments for `splash serve`; see `splash serve --help`.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.homebrew.enable;
        message = "services.splash installs Splash through Homebrew; set homebrew.enable = true.";
      }
    ];

    homebrew = {
      # Homebrew refuses to load third-party taps that are not marked trusted.
      taps = [
        {
          name = "incoai/tap";
          trusted = true;
        }
      ];
      brews = [ "incoai/tap/splash" ];
    };

    launchd.user.agents.splash.serviceConfig = {
      # Activation loads agents before it runs Homebrew, so on the first switch
      # the binary does not exist yet: wait for it. Not with wait4path, which
      # only looks again when something is mounted.
      ProgramArguments = [
        "/bin/sh"
        "-c"
        ''until [ -x "$0" ]; do sleep 5; done; exec "$0" "$@"''
        "${config.homebrew.prefix}/bin/splash"
        "serve"
        "--model"
        cfg.model
        "--host"
        cfg.host
        "--port"
        (toString cfg.port)
      ]
      # Splash rejects requests for any other host name (DNS rebinding).
      ++ lib.concatMap (name: [
        "--allowed-host"
        name
      ]) cfg.tailnetNames
      ++ cfg.extraArgs;

      KeepAlive = true;
      RunAtLoad = true;
      # Upstream's advice for launchd: Splash already retries a failing engine
      # itself, and wants 30 s to finish requests before it is killed.
      ThrottleInterval = 60;
      ExitTimeOut = 30;

      StandardOutPath = "/tmp/splash.out.log";
      StandardErrorPath = "/tmp/splash.err.log";
    };

    # In the foreground, so that the forward goes away with the agent instead of
    # staying behind in Tailscale's own state.
    launchd.user.agents.splash-tailnet = lib.mkIf (cfg.tailnetNames != [ ]) {
      serviceConfig = {
        ProgramArguments = [
          "/bin/sh"
          "-c"
          # No exec: started by launchd itself, the app's binary opens the app
          # instead of acting as the CLI, whatever TAILSCALE_BE_CLI says.
          ''until [ -x "$0" ]; do sleep 5; done; "$0" "$@"; exit $?''
          "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
          "serve"
          "--yes"
          "--tcp=${toString cfg.port}"
          "tcp://localhost:${toString cfg.port}"
        ];
        EnvironmentVariables.TAILSCALE_BE_CLI = "1";

        KeepAlive = true;
        RunAtLoad = true;
        ThrottleInterval = 30; # Tailscale may still be starting, or logged out

        StandardOutPath = "/tmp/splash-tailnet.log";
        StandardErrorPath = "/tmp/splash-tailnet.log";
      };
    };
  };
}
