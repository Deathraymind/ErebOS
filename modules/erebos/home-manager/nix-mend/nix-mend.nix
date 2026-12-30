# Home Manager module. Keep nix-mend.py and nix-fixer.md next to this file.
{ pkgs, ... }:
{
  home.packages = [
    (pkgs.writers.writePython3Bin "nix-mend" { doCheck = false; } (builtins.readFile ./nix-mend.py))
  ];
  xdg.configFile."opencode/agents/nix-fixer.md".source = ./nix-fixer.md;
}
