{ username, ... }:

# Syncthing: continuous peer-to-peer file synchronisation between your
# devices, without a cloud server. Its web UI runs at http://127.0.0.1:8384.
{
  services.syncthing = {
    enable = true;
    user = username;
    dataDir = "/home/${username}";
    configDir = "/home/${username}/.config/syncthing";
    openDefaultPorts = true;
  };
}
