# hashi (Chuwi Intel i3)

Enable Intel virtualization (VT-x) in firmware. Boot the NixOS installer in UEFI mode on wired Ethernet. Prepare and mount the intended root filesystem at `/mnt` and the EFI system partition at `/mnt/boot`. The checked-in hardware module is a label-based baseline, not a scan of the Chuwi.

From a root shell, clone this repository into `/mnt/etc/nixos`, then:

```sh
cd /mnt/etc/nixos
nixos-generate-config --root /mnt --show-hardware-config > hosts/hashi/hardware-configuration.nix
```

In `hosts/hashi/configuration.nix`, set `users.users.sunoke.openssh.authorizedKeys.keys` to a list containing your workstation's SSH **public** key. Without a key you will need the local console. Review the generated mounts, then:

```sh
nixos-install --flake .#hashi
nixos-enter --root /mnt -c 'passwd sunoke'
```

Save the actual hardware configuration and public-key change to Git. Reboot into the installed system. From the workstation, run `ssh -L 9090:127.0.0.1:9090 sunoke@HASHI_IP` (replace `HASHI_IP` with its DHCP address). Keep the session open and visit `https://localhost:9090`, log in with the local password, and select **Virtual Machines**. Port 9090 is not opened in the host firewall.

To verify on the host: `ls -l /dev/kvm` and `virsh -c qemu:///system list --all`. An empty VM list is expected on first boot.
