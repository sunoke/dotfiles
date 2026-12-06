# Baseline for UEFI with a plain ext4 root and FAT EFI partition.
# Replace with nixos-generate-config output on the actual machine.
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];
  boot.initrd.availableKernelModules = [ "xhci_pci" "ahci" "nvme" "sd_mod" "sdhci_pci" "mmc_block" "usb_storage" ];
  fileSystems."/" = {
    device = "/dev/disk/by-label/hashi-root";
    fsType = "ext4";
  };
  fileSystems."/boot" = {
    device = "/dev/disk/by-label/HASHI_EFI";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };
}
