{ config, lib, ... }:

# Tailscale: a private mesh VPN between your devices and people you share a
# machine with, without opening ports to the public internet. Log in once
# with `sudo tailscale up`.
#
# By default tailscaled adds its own firewall rules ahead of NixOS's and
# accepts everything arriving over tailscale0. Here netfilter-mode=off lets
# NixOS's firewall stay in charge, and a dedicated chain drops everything
# arriving on tailscale0 except replies and ports explicitly listed in
# `networking.firewall.interfaces.tailscale0.allowedTCPPorts` /
# `allowedUDPPorts` (for example in a config repo's own network/tailscale.nix).
let
  firewall = config.networking.firewall;
  tailnet = firewall.interfaces.tailscale0 or { allowedTCPPorts = [ ]; allowedUDPPorts = [ ]; };
  chain = "nixos-fw-tailscale";
  # Built-in targets (ACCEPT, LOG, DROP, REJECT), never NixOS's own chains
  # (nixos-fw-accept, nixos-fw-log-refuse), which the firewall deletes and
  # recreates on reload.
  accept = proto: ports: lib.concatMapStrings (port: ''
    "$iptables" -w -A ${chain} -p ${proto} --dport ${toString port} -j ACCEPT
  '') ports;
  refuse = lib.optionalString firewall.logRefusedConnections ''
    "$iptables" -w -A ${chain} -p tcp --syn -j LOG --log-level info --log-prefix "refused connection: "
  '' + (if firewall.rejectPackets then ''
    "$iptables" -w -A ${chain} -p tcp ! --syn -j REJECT --reject-with tcp-reset
    "$iptables" -w -A ${chain} -j REJECT
  '' else ''
    "$iptables" -w -A ${chain} -j DROP
  '');
in
{
  services.tailscale = {
    enable = true;
    # UDP 41641, so peers connect directly instead of through Tailscale's
    # relays.
    openFirewall = true;
    # Leave firewalling to NixOS so other modules' LAN ports (ALVR, Steam,
    # etc.) aren't exposed over Tailscale by default.
    extraSetFlags = [ "--netfilter-mode=off" ];
  };

  networking.firewall.extraCommands = ''
    for iptables in iptables ip6tables; do
      "$iptables" -w -N ${chain} 2> /dev/null || "$iptables" -w -F ${chain}
      "$iptables" -w -A ${chain} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
      ${accept "tcp" tailnet.allowedTCPPorts}${accept "udp" tailnet.allowedUDPPorts}
      ${refuse}
      "$iptables" -w -I nixos-fw 1 -i tailscale0 -j ${chain}
    done
  '';
  networking.firewall.extraStopCommands = ''
    for iptables in iptables ip6tables; do
      "$iptables" -w -F ${chain} 2> /dev/null || true
    done
  '';
}
