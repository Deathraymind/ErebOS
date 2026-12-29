{
  config,
  pkgs,
  ...
}: {
  imports = [
    ./desktop-logic.nix
    ./steam.nix
    ./stylix.nix
    ./defaultApplications.nix
    ./cachy.nix
    ./autologin.nix
    ./llama.nix
    ./llama-config.nix
    ./screenshot.nix
    ./display-settings.nix
    ./questlink.nix
  ];
}
