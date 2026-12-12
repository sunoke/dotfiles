{ pkgs, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "hashi";
  networking.useDHCP = true; # Keep existing management DHCP on enp2s0.

  # Staging: only the unplugged port is enslaved. br-lan connects VMs only
  # until the managed switch and a replacement management path are ready.
  networking.bridges = {
    br-wan.interfaces = [ "enp1s0" ];
    br-lan.interfaces = [ ];
  };
  networking.dhcpcd.denyInterfaces = [ "enp1s0" "br-wan" "br-lan" ];
  # These are L2 links for the guests, not host IPv6 endpoints (even link-local).
  boot.kernel.sysctl = {
    "net.ipv6.conf.enp1s0.disable_ipv6" = 1;
    "net.ipv6.conf.br-wan.disable_ipv6" = 1;
    "net.ipv6.conf.br-lan.disable_ipv6" = 1;
  };
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelModules = [ "kvm-intel" ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  virtualisation.libvirtd = {
    enable = true;
    dbus.enable = true;
  };
  # The system D-Bus bridge opens its own polkit-checked libvirt connection.
  users.users.libvirtdbus.extraGroups = [ "libvirtd" ];

  # Cockpit Machines uses virt-install from this package to create guests.
  environment.systemPackages = [ pkgs.virt-manager ];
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
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFR7zzfCbnn4skRNgWEL14ToqNe2KPNOxS2CoH77p0Ox sunoke@kichi"
    ];
  };
  system.stateVersion = "26.11";
}
