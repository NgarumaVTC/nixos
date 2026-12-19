# lango1 – Platte der Hetzner-Cloud-VM (CPX02, 20 GB)
#
# Hybrid-Layout: Das Rescue-System bootete am 2026-12-19 per UEFI, der Plan
# ging von SeaBIOS aus. EF02 (BIOS-Boot für GRUB) + ESP decken beide Wege ab.
# /boot liegt auf der ESP (vfat), GRUB muss ZFS also nie lesen.
{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_136922691";
      content = {
        type = "gpt";
        partitions = {
          bios = {
            size = "1M";
            type = "EF02";
          };
          ESP = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          zfs = {
            size = "100%";
            content = {
              type = "zfs";
              pool = "zroot";
            };
          };
        };
      };
    };

    zpool.zroot = {
      type = "zpool";
      rootFsOptions = {
        compression = "on";
        acltype = "posixacl";
        xattr = "sa";
        atime = "off";
        mountpoint = "none";
      };
      datasets = {
        root = {
          type = "zfs_fs";
          mountpoint = "/";
          options.mountpoint = "legacy";
        };
        nix = {
          type = "zfs_fs";
          mountpoint = "/nix";
          options.mountpoint = "legacy";
        };
        # Notreserve gegen Vollaufen: im Ernstfall `zfs set refreservation=none zroot/reserved`
        reserved = {
          type = "zfs_fs";
          options = {
            mountpoint = "none";
            refreservation = "1G";
          };
        };
      };
    };
  };
}
