# Mirror Gaming Mode onto the NanoKVM.
#
# The KVM captures the iGPU's HDMI output, while gamescope drives exactly one
# connector: the TV on the Radeon. Nothing draws on the iGPU, so the KVM only
# ever saw an empty text console. gamescope also publishes its picture as a
# PipeWire stream, which this copies onto the iGPU at 1080p, the most the KVM
# accepts. The TV output is not involved.
{
  lib,
  pkgs,
  ...
}:
let
  # By path, since cardN numbering changes between boots on this machine.
  card = "/dev/dri/by-path/pci-0000:00:02.0-card";

  mirror = pkgs.writeShellApplication {
    name = "kvm-mirror";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gst_all_1.gstreamer
      jq
      pipewire
      systemd
    ];
    runtimeEnv.GST_PLUGIN_SYSTEM_PATH_1_0 = lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0" (
      with pkgs;
      [
        gst_all_1.gstreamer
        gst_all_1.gst-plugins-base
        gst_all_1.gst-plugins-bad
        pipewire
      ]
    );
    text = ''
      # Serials of all gamescope streams, oldest first: the session's own, then
      # any a game nested inside it. Matched on media.name because node.name
      # follows the (wrapped) binary's name.
      streams() {
        pw-dump 2>/dev/null | jq -r '
          [.[] | .info.props? // empty
            | select(."media.class" == "Video/Source" and ."media.name" == "gamescope")
            | ."object.serial"] | sort | .[]' 2>/dev/null || true
      }
      present() { streams | grep -qx "$serial"; }
      # Ask twice, so one failed query is not mistaken for gamescope exiting.
      alive() { present || { sleep 0.5; present; }; }

      # gamescope 3.17.3 aborts, taking Steam with it, if a consumer of its
      # stream disconnects while a frame is being copied (destroy_buffer in
      # pipewire.cpp). So never leave first: when told to stop, keep going
      # until gamescope is gone. TimeoutStopSec bounds the wait.
      stopping=
      trap 'stopping=1' TERM

      # Only in Gaming Mode: GNOME drives the iGPU output itself, and could not
      # if this were holding the card.
      until systemctl --user is-active --quiet gamescope-session.service \
        && serial=$(streams | head -n1) && [ -n "$serial" ]; do
        [ -z "$stopping" ] || exit 0
        sleep 1
      done

      # kmssink cannot find the card by bus ID here, so hand it an open fd.
      # force-modesetting is what puts the picture above the console.
      exec 9<>${card}
      gst-launch-1.0 -q \
        pipewiresrc target-object="$serial" do-timestamp=true \
        ! video/x-raw,format=BGRx \
        ! queue max-size-buffers=1 leaky=downstream \
        ! videorate drop-only=true max-rate=30 \
        ! videoconvertscale n-threads=2 \
        ! video/x-raw,format=BGRx,width=1920,height=1080 \
        ! kmssink fd=9 sync=false force-modesetting=true &
      gst=$!
      exec 9>&-

      # Losing the stream does not reliably end the pipeline, so watch for it
      # and let systemd start over against the next one.
      while kill -0 "$gst" 2>/dev/null && alive; do
        if [ -n "$stopping" ]; then sleep 0.3; else sleep 2; fi
      done
      kill "$gst" 2>/dev/null || true
      wait "$gst" || true
    '';
  };
in
{
  systemd.user.services = {
    kvm-mirror = {
      description = "Mirror Gaming Mode to the NanoKVM";
      # Leaving Gaming Mode stops this target. Not ordered after it, or its
      # stop would wait for this unit, which in turn waits for gamescope.
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      # Restarting it mid-session is what can crash gamescope, see above.
      restartIfChanged = false;
      serviceConfig = {
        ExecStart = lib.getExe mirror;
        Restart = "always";
        RestartSec = 3;
        # SIGTERM only the script, not the pipeline it is keeping alive.
        KillMode = "mixed";
        TimeoutStopSec = 30;
        # Games come first.
        Nice = 10;
      };
    };

    # gamescope never reconnects to a restarted PipeWire, so an upgrade that
    # bounced it would blank the mirror until the next session. The new version
    # is picked up at the next login instead. This covers pipewire.socket too,
    # which is only ever restarted along with the service.
    pipewire.restartIfChanged = false;
  };
}
