# Pins the AMD GPU to high clocks for LLM work. Shared by ocak.nix (desktop) and
# llama.nix (node1). Not started at boot: `systemctl start gpu-high` to pin,
# `systemctl stop gpu-high` to go back to auto.
{
  systemd.services.gpu-high = {
    description = "Keep the AMD GPU awake with high clocks for LLM work";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
        echo on > "$(dirname "$f")/power/control"
        echo high > "$f"
      done
    '';
    preStop = ''
      for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do
        echo auto > "$f"
        echo auto > "$(dirname "$f")/power/control"
      done
    '';
  };
}
