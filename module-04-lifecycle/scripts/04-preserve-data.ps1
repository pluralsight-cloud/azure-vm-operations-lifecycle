#Requires -Modules Az.Compute
<#
  Module 4 — Az parity for 04-preserve-data.sh.
#>
$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'; $vm='vm-globomantics-web'; $vm2='vm-globomantics-web2'
$dataDisk='disk-globomantics-data-01'; $golden='disk-globomantics-os-goldenknown'

# 1) Incremental snapshot of the data disk.
$disk    = Get-AzDisk -ResourceGroupName $rg -DiskName $dataDisk
$snapCfg = New-AzSnapshotConfig -SourceUri $disk.Id -Location $disk.Location -CreateOption Copy -Incremental
New-AzSnapshot -ResourceGroupName $rg -Snapshot $snapCfg `
  -SnapshotName ("snap-globomantics-data-{0}" -f (Get-Date -Format 'yyyyMMdd'))

# 2) Detach the data disk from VM, attach to VM2, then reattach to the primary.
$v = Get-AzVM -ResourceGroupName $rg -Name $vm
Remove-AzVMDataDisk -VM $v -Name $dataDisk; Update-AzVM -ResourceGroupName $rg -VM $v
$v2 = Get-AzVM -ResourceGroupName $rg -Name $vm2
Add-AzVMDataDisk -VM $v2 -Name $dataDisk -ManagedDiskId $disk.Id -Lun 0 -Caching None -CreateOption Attach
Update-AzVM -ResourceGroupName $rg -VM $v2

$v2 = Get-AzVM -ResourceGroupName $rg -Name $vm2
Remove-AzVMDataDisk -VM $v2 -Name $dataDisk; Update-AzVM -ResourceGroupName $rg -VM $v2
$v = Get-AzVM -ResourceGroupName $rg -Name $vm
Add-AzVMDataDisk -VM $v -Name $dataDisk -ManagedDiskId $disk.Id -Lun 0 -Caching None -CreateOption Attach
Update-AzVM -ResourceGroupName $rg -VM $v

# 3) OS-disk swap — no deallocation required.
# If the known-good OS disk doesn't exist yet (fresh/rebuilt lab, or the prereq
# wasn't run), build it from a snapshot of the CURRENT OS disk. Sourcing it from
# this VM's own OS disk guarantees the swap requirements: identical size, Gen2,
# and Trusted Launch security type, inherited through the snapshot.
if (-not (Get-AzDisk -ResourceGroupName $rg -DiskName $golden -ErrorAction SilentlyContinue)) {
  Write-Host "Golden OS disk '$golden' not found — building it from the current OS disk..."
  $cur     = Get-AzVM -ResourceGroupName $rg -Name $vm
  $curId   = $cur.StorageProfile.OsDisk.ManagedDisk.Id
  $curDisk = Get-AzDisk -ResourceGroupName $rg -DiskName ($curId.Split('/')[-1])
  $osSnapCfg = New-AzSnapshotConfig -SourceUri $curId -Location $curDisk.Location -CreateOption Copy -Incremental
  New-AzSnapshot -ResourceGroupName $rg -Snapshot $osSnapCfg -SnapshotName 'snap-globomantics-os-golden'
  $osSnap  = Get-AzSnapshot -ResourceGroupName $rg -SnapshotName 'snap-globomantics-os-golden'
  # A zonal VM's OS disk must live in the SAME zone as the VM, or the attach
  # fails with "not in zone 'N'". Create the disk in the VM's zone (if zonal).
  $newCfg  = New-AzDiskConfig -Location $curDisk.Location -CreateOption Copy -SourceResourceId $osSnap.Id
  if ($cur.Zones) { $newCfg = New-AzDiskConfig -Location $curDisk.Location -CreateOption Copy -SourceResourceId $osSnap.Id -Zone $cur.Zones }
  New-AzDisk -ResourceGroupName $rg -DiskName $golden -Disk $newCfg
}

$gold = Get-AzDisk -ResourceGroupName $rg -DiskName $golden
$v = Get-AzVM -ResourceGroupName $rg -Name $vm
Set-AzVMOSDisk -VM $v -ManagedDiskId $gold.Id -Name $gold.Name
Update-AzVM -ResourceGroupName $rg -VM $v
Restart-AzVM -ResourceGroupName $rg -Name $vm
