# The home network

`modules/network/home-network.nix`, on the laptops only. SuccubiOS itself opens a laptop's SSH server (when it has one) and announces its name over mDNS on whatever network it joins. Here those are for home:

- SSH, mDNS and Steam's Remote Play discovery are open on the home Wi-Fi only, and Avahi runs only there, so away from home a laptop accepts nothing and doesn't announce its name.
- Home is one of the password-protected Wi-Fi names below. NetworkManager re-checks on every connect and disconnect.
- It's what lets `deploy-laptops` find and reach a laptop at home, and lets a laptop reach local services on your home network.

Needs `system/secrets.nix`, as the names are a sops secret, and the file below. A laptop missing either keeps its ports open on every network, as without this module, and each deploy warns about it.

## The Wi-Fi names that count as home

`secrets/home-network.yaml` holds them. One name per line under `home-wifi`, exactly as `nmcli -t -f NAME connection show` lists them. A separate file, so it can be rewritten with the public key alone, from any machine:

```fish
cd ~/.succubi-os
printf 'home-wifi: |\n  First-Name\n  Second-Name\n' > /tmp/hn.yaml
sops --filename-override secrets/home-network.yaml -e /tmp/hn.yaml > secrets/home-network.yaml
rm /tmp/hn.yaml
```

That replaces the whole list, so give every name each time. Or edit it in place with the machine key: `sudo env SOPS_AGE_KEY_FILE=/var/lib/sops-nix/key.txt sops secrets/home-network.yaml`. Deploy afterwards; a laptop already at home re-checks at its next connect, or right away with `sudo home-network-firewall`.
