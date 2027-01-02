# Radiance, an LLM server for newer AMD cards, in a locked-down Docker container.
# Each host sets its GPU and models in ErebOS.radiance.
# Models go in /var/lib/radiance/models.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.ErebOS.radiance;
  yaml = pkgs.formats.yaml {};
in {
  options.ErebOS.radiance = {
    gpu = lib.mkOption {type = lib.types.str;}; # the card's ID, looks like "GPU-0123456789abcdef"
    settings = lib.mkOption {type = yaml.type;}; # radiance.yaml, see docs/GUIDE.md in its repo
  };

  config = {
    virtualisation.docker.enable = true;
    virtualisation.oci-containers.backend = "docker";

    virtualisation.oci-containers.containers.radiance = {
      serviceName = "radiance";
      autoStart = false; # start it by hand until we build the image ourselves
      image = "stilldeadcode/radiance:2.13.0";
      cmd = ["--config" "/radiance.yaml"];
      ports = ["127.0.0.1:8090:8000"]; # only this PC can use it
      volumes = [
        "/var/lib/radiance/models:/models:ro"
        "${yaml.generate "radiance.yaml" cfg.settings}:/radiance.yaml:ro"
      ];
      devices = ["/dev/kfd" "/dev/dri"];
      environment.ROCR_VISIBLE_DEVICES = cfg.gpu;

      # Same limits as Radiance's own compose file: no root, no privileges, and
      # Docker's normal syscall filter plus the few calls it needs.
      user = "65532:65532";
      capabilities.ALL = false;
      extraOptions = [
        "--init"
        "--group-add=${toString config.ids.gids.render}"
        "--security-opt=no-new-privileges"
        "--security-opt=seccomp=${./radiance-seccomp.json}"
        "--ulimit=memlock=-1"
      ];
    };
  };
}
