#!/usr/bin/env bash
# Module 4, prereq — ensure the Premium SSD v2 data disk (LUN 0) is formatted
# and mounted at /datadrive before the lifecycle demos run.
#
# The course assumes Module 1 left the data disk formatted and mounted at
# /datadrive. On a freshly (re)built lab VM that guest-side setup can be
# missing: the data disk is attached at LUN 0 but has no filesystem and no
# mount, so the 03-volatile-vs-persistent marker write fails with
#   tee: /datadrive/marker.txt: No such file or directory
# This script makes /datadrive present and persistent.
#
# Idempotent and safe to re-run: it formats ONLY if the disk has no filesystem,
# and it adds the /etc/fstab line only once.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"

# Confirm the data disk is actually attached (control plane) before touching the guest.
# Empty output here means the disk isn't attached — attach disk-globomantics-data-01
# at LUN 0 first, then re-run.
az vm show -g "$RG" -n "$VM" \
  --query "storageProfile.dataDisks[].{name:name,lun:lun}" -o table

# Format (only if needed), mount at /datadrive, and persist by UUID in /etc/fstab.
# The block below runs INSIDE the VM via RunShellScript — single quotes keep the
# operator shell from expanding $dev/$uuid/$(...) so they evaluate on the guest.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript --scripts '
set -e
dev=/dev/disk/azure/scsi1/lun0
sudo mkdir -p /datadrive
if ! sudo blkid "$dev" >/dev/null 2>&1; then
  sudo mkfs.ext4 -F "$dev"          # only runs when the disk has no filesystem
fi
uuid=$(sudo blkid -s UUID -o value "$dev")
grep -q "$uuid" /etc/fstab || echo "UUID=$uuid /datadrive ext4 defaults,nofail 0 2" | sudo tee -a /etc/fstab
sudo mount -a
df -h /datadrive
'
