{ pkgs, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "hashi";
  networking.useDHCP = true;
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelModules = [ "kvm-intel" ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  virtualisation.libvirtd = {
    enable = true;
    dbus.enable = true;
  };
  services.cockpit = {
    enable = true;
    plugins = [ pkgs.cockpit-machines ];
    openFirewall = false;
    settings.WebService.LoginTo = false;
  };
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
  users.users.sunoke = {
    isNormalUser = true;
    extraGroups = [ "wheel" "libvirtd" ];
    # Add your workstation public key to openssh.authorizedKeys.keys before install.
  };
  system.stateVersion = "26.11";
}
