#requires -Modules Az.Compute, Az.Resources
<#
  Module 5 — Az parity for 05-reuse-data-disk.sh.
#>
$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'
$srcDisk='disk-globomantics-data-01'; $snapName="snap-globomantics-data-$(Get-Date -Format yyyyMMdd)"
$restored='disk-globomantics-data-restored'; $targetVm='vm-globomantics-web-04'
$gallery='gal_globomantics'; $imageDef='img-globomantics-web'

$disk = Get-AzDisk -ResourceGroupName $rg -DiskName $srcDisk
$snapCfg = New-AzSnapshotConfig -SourceUri $disk.Id -Location $disk.Location `
             -CreateOption Copy -Incremental
New-AzSnapshot -ResourceGroupName $rg -SnapshotName $snapName -Snapshot $snapCfg

# PSSDv2: wait for the snapshot's background copy before restoring.
do {
  Start-Sleep -Seconds 15
  $snap = Get-AzSnapshot -ResourceGroupName $rg -SnapshotName $snapName
} while ($snap.CompletionPercent -lt 100)

$diskCfg = New-AzDiskConfig -Location $snap.Location -Zone '1' `
             -AccountType PremiumV2_LRS -CreateOption Copy -SourceResourceId $snap.Id
New-AzDisk -ResourceGroupName $rg -DiskName $restored -Disk $diskCfg

# The NEW disk starts its OWN background copy — separate from the snapshot's.
# Wait for that too before relying on it.
do {
  Start-Sleep -Seconds 15
  $new = Get-AzDisk -ResourceGroupName $rg -DiskName $restored
} while ($new.CompletionPercent -lt 100)

# Attach DECLARATIVELY, through the SAME desired-state file 04-version-images deployed —
# not a manual Add-AzVMDataDisk the template would then know nothing about.
$img110 = (Get-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
           -GalleryImageDefinitionName $imageDef -Name '1.1.0').Id
$sshKey = Get-Content ~/.ssh/id_rsa.pub -Raw
@"
using none
param location = 'westus2'
param vmSize = 'Standard_D2ds_v5'
param zone = '1'
param dataStorageAccountName = 'stglobomanticslob'
param dataKeyVaultName = 'kv-globomantics-lob'
param vmName = '$targetVm'
param imageVersionId = '$img110'
param adminPublicKey = '$sshKey'
param dataDiskMode = 'existing'
param existingDataDiskId = '$($new.Id)'
param baselineVersion = '1.1.0'
"@ | Set-Content -Path './vm-globomantics-prod.bicepparam'

# Same tagged checkout 04-version-images committed to — keeps this deploy on the exact
# same desired state, not whatever is on disk in this working copy.
$templatePath = Join-Path $env:TEMP 'vm-globomantics-1.1.0.bicep'
New-AzResourceGroupDeployment -ResourceGroupName $rg -TemplateFile $templatePath `
  -TemplateParameterFile './vm-globomantics-prod.bicepparam'  

# Attaching only makes the block device visible to the guest — mount it and
# prove the recovered data is actually there before calling this done.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $targetVm -CommandId 'RunShellScript' `
  -ScriptString 'lsblk -f; sudo mount -a; mountpoint /datadrive; cat /datadrive/marker.txt'
