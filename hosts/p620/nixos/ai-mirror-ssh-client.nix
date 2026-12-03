# Dedicated SSH client for the ai-mirror MCP endpoints (#3364). Use it only as
# `ssh -F ~/.config/ai-mirror/ssh_config ai-mirror-<host>`: -F skips the
# ordinary ~/.ssh/config and /etc/ssh/ssh_config, whose fleet aliases do not
# check host keys and may offer other identities. The private keys under
# ~/.ssh/ai-mirror/ are owner-managed and never enter Nix.
let
  fleet = import ../../common/fleet.nix;
  hostKeys = import ../../common/fleet-ssh-host-keys.nix;
  targets = [ "p620" "razer" "p510" ];
in
{
  home-manager.users.olafkfreund = { config, lib, ... }:
    let
      dir = "${config.xdg.configHome}/ai-mirror";
    in
    {
      xdg.configFile."ai-mirror/known_hosts".text =
        lib.concatMapStrings (h: "ai-mirror-${h} ${hostKeys.${h}}\n") targets;

      xdg.configFile."ai-mirror/ssh_config".text = lib.concatMapStrings
        (h: ''
          Host ai-mirror-${h}
            HostName ${fleet.${h}.tailnet}
            User olafkfreund
            HostKeyAlias ai-mirror-${h}
            HostKeyAlgorithms ssh-ed25519
            StrictHostKeyChecking yes
            UpdateHostKeys no
            GlobalKnownHostsFile none
            UserKnownHostsFile ${dir}/known_hosts
            IdentityFile ${config.home.homeDirectory}/.ssh/ai-mirror/${h}
            IdentitiesOnly yes
            PreferredAuthentications publickey
            PubkeyAuthentication yes
            PasswordAuthentication no
            KbdInteractiveAuthentication no
            BatchMode yes
            ForwardAgent no
            RequestTTY no
        '')
        targets;
    };
}
