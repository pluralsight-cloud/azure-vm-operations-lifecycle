#Requires -Modules Az.Compute
<#
  Module 4, prereq — Az parity for 01-mount-data-disk.sh.

  Ensures the Premium SSD v2 data disk (LUN 0) is formatted and mounted at
  /datadrive before the lifecycle demos run. On a freshly (re)built lab VM the
  guest-side setup Module 1 normally does can be missing, and the 03-volatile-vs-persistent marker
  write fails with "tee: /datadrive/marker.txt: No such file or directory".

  Idempotent and safe to re-run: formats ONLY if the disk has no filesystem, and
  adds the /etc/fstab line only once. The guest work is Linux shell, so it runs
  inside the VM via RunShellScript.
#>
$ErrorActionPreference = 'Stop'
$rg = 'rg-globomantics-prod'; $vm = 'vm-globomantics-web'

# Confirm the data disk is attached (empty output => attach disk-globomantics-data-01
# at LUN 0 first, then re-run).
(Get-AzVM -ResourceGroupName $rg -Name $vm).StorageProfile.DataDisks |
  Select-Object Name, Lun

# Linux guest script — single-quoted here-string keeps PowerShell from touching $dev/$uuid.
$guest = @'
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
'@

Invoke-AzVMRunCommand -ResourceGroupName $rg -Name $vm `
  -CommandId 'RunShellScript' -ScriptString $guest |
  Select-Object -ExpandProperty Value
