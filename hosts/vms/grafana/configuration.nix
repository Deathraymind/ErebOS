{
  config,
  pkgs,
  ...
}: {
  # ---------- boot / base ----------
  # Incus VMs boot UEFI. If the VM's original /etc/nixos/configuration.nix
  # used something different, copy its bootloader lines instead.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "grafana";
  networking.useDHCP = true;
  # Static address instead of DHCP (interface name from `ip a` = enp5s0):
  # networking.useDHCP = false;
  # networking.interfaces.enp5s0.ipv4.addresses = [{ address = "192.168.60.2"; prefixLength = 24; }];
  # networking.defaultGateway = "192.168.60.1";
  # networking.nameservers = [ "192.168.60.1" ];

  time.timeZone = "Asia/Tokyo";
  nix.settings.experimental-features = ["nix-command" "flakes"];

  # Lets Incus see in-guest disk/memory usage (needed for the metrics)
  virtualisation.incus.agent.enable = true;

  # Thin-provisioned ZFS zvol: hand freed blocks back to the pool
  services.fstrim.enable = true;

  users.users.deathraymind = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAA_REPLACE_WITH_YOUR_PUBKEY deathraymind@ErebOS"
    ];
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  environment.systemPackages = with pkgs; [vim git curl htop];

  # ---------- secrets (sops-nix) ----------
  sops = {
    defaultSopsFile = ../../../secrets/grafana.yaml; # adjust to your repo layout
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];

    secrets = {
      incus-metrics-crt = {
        owner = "prometheus";
        restartUnits = ["prometheus.service"];
      };
      incus-metrics-key = {
        owner = "prometheus";
        restartUnits = ["prometheus.service"];
      };
      grafana-admin-password = {
        owner = "grafana";
        restartUnits = ["grafana.service"];
      };
      grafana-secret-key = {
        owner = "grafana";
        restartUnits = ["grafana.service"];
      };
    };
  };

  # ---------- Prometheus: collects + stores metrics ----------
  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1"; # only Grafana talks to it
    port = 9090;
    retentionTime = "90d";

    scrapeConfigs = [
      {
        # Each Incus cluster member serves metrics for its own instances
        job_name = "incus";
        metrics_path = "/1.0/metrics";
        scheme = "https";
        static_configs = [
          {
            targets = [
              "192.168.1.100:8444" # node1 / DellT420
              "192.168.1.99:8444" # node2
              "192.168.1.102:8444" # cm220-1
              # "CM220-2_IP:8444"    # cm220-2
            ];
          }
        ];
        tls_config = {
          cert_file = config.sops.secrets.incus-metrics-crt.path;
          key_file = config.sops.secrets.incus-metrics-key.path;
          insecure_skip_verify = true; # Incus server cert is self-signed
        };
      }
      {
        # Host-level disk/RAM/CPU (root disk + ZFS pool) from node_exporter
        job_name = "node";
        static_configs = [
          {
            targets = [
              "192.168.1.100:9100"
              "192.168.1.99:9100"
              "192.168.1.102:9100"
              # "CM220-2_IP:9100"
              "127.0.0.1:9100" # this VM
            ];
          }
        ];
      }
    ];

    exporters.node = {
      enable = true;
      listenAddress = "127.0.0.1";
      enabledCollectors = ["systemd"];
    };
  };

  # ---------- Grafana: dashboards + alerts ----------
  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "0.0.0.0"; # switch to "192.168.60.2" once the VM has that address
        http_port = 3000;
      };
      security = {
        admin_user = "admin";
        admin_password = "$__file{${config.sops.secrets.grafana-admin-password.path}}";
        secret_key = "$__file{${config.sops.secrets.grafana-secret-key.path}}";
      };
      analytics.reporting_enabled = false;
    };

    provision.datasources.settings.datasources = [
      {
        name = "Prometheus";
        type = "prometheus";
        url = "http://127.0.0.1:9090";
        isDefault = true;
      }
    ];
  };

  networking.firewall.allowedTCPPorts = [3000];

  # Installed from the nixos-minimal-26.05 ISO: keep at the install release
  system.stateVersion = "26.05";
}
