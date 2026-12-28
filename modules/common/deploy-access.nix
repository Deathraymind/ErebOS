# Lets deathraymind deploy without a sudo password.
# Import this on every host the agent should be able to update.
#
# Tradeoff: whoever holds deathraymind's SSH key has root on these hosts.
{
  security.sudo.extraRules = [
    {
      users = ["deathraymind"];
      commands = [
        {
          command = "ALL";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];

  # Needed to accept store paths copied from the desktop.
  nix.settings.trusted-users = ["root" "deathraymind"];
}
