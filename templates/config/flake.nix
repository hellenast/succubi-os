{
  description = "My machines, on SuccubiOS";

  # The OS: every module, the installer, the deploy tools. flake.lock pins
  # the commit this machine runs, and through it nixpkgs and the rest, as
  # that commit was tested. The bar's Deploy moves it to the latest
  # (`nix flake update succubi-os` does the same by hand).
  # "github:hellenast/succubi-os" is the stable version, and with "/dev" at
  # the end the unstable one, where the next version is made.
  inputs.succubi-os.url = "github:hellenast/succubi-os/dev";

  # One machine per folder in hosts/, named after it. More inputs and
  # outputs of your own can go next to these.
  outputs = inputs: inputs.succubi-os.lib.mkFlake { inherit inputs; root = ./.; };
}
