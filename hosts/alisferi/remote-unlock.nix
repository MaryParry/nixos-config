{ config, pkgs, ... }:

# Unlock the LUKS disks from anywhere on the tailnet. Early boot reuses
# alisferi's own Tailscale login and runs an SSH server on port 2222:
#   ssh -p 2222 root@alisferi
#   systemd-tty-ask-password-agent     # type the LUKS password
#
# One-time setup (as root, before the first rebuild with this file):
#   mkdir -p /etc/secrets/initrd
#   ssh-keygen -t ed25519 -N "" -f /etc/secrets/initrd/ssh_host_ed25519_key
#
# The Tailscale state is copied into the initrd on every rebuild; if
# alisferi ever logs into Tailscale again, rebuild so the copy is current.
# The initrd sits unencrypted on /boot, so anyone with the physical disk
# could take over alisferi's Tailscale identity
let
  secrets = "/etc/secrets/initrd";
in
{
  boot.initrd.availableKernelModules = [ "e1000e" ];

  boot.initrd.network = {
    enable = true;
    ssh = {
      enable = true;
      port = 2222;
      hostKeys = [ "${secrets}/ssh_host_ed25519_key" ];
      authorizedKeys = config.users.users.saponela.openssh.authorizedKeys.keys;
    };
  };

  boot.initrd.secrets."/var/lib/tailscale/tailscaled.state" = "/var/lib/tailscale/tailscaled.state";

  boot.initrd.systemd = {
    # Sorts before the 40-enp0s31f6.network (DHCP=no) generated from networking.interfaces
    network.networks."10-lan" = {
      matchConfig.MACAddress = "0c:9d:92:79:bb:22";
      networkConfig.DHCP = "yes";
    };

    # tailscaled needs DNS and CA certs to reach headscale
    contents = {
      "/etc/resolv.conf".text = "nameserver 1.1.1.1\nnameserver 9.9.9.9\n";
      "/etc/ssl/certs/ca-certificates.crt".source = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    };

    storePaths = [ "${pkgs.tailscale}/bin/tailscaled" ];

    services.tailscaled-unlock = {
      description = "Tailscale for remote LUKS unlock";
      wantedBy = [ "initrd.target" ];
      after = [ "network.target" "initrd-nixos-copy-secrets.service" ];
      before = [ "shutdown.target" ];
      conflicts = [ "shutdown.target" ];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        # Stopped before switch-root, so it never runs alongside the real tailscaled.
        # Userspace networking needs no tun device and hands incoming
        # tailnet connections to sshd on localhost
        ExecStart = "${pkgs.tailscale}/bin/tailscaled --state=/var/lib/tailscale/tailscaled.state --socket=/run/tailscale/tailscaled.sock --tun=userspace-networking";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
