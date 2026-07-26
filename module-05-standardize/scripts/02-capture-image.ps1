#requires -Modules Az.Compute, Az.Network

$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'; $loc='westus2'; $srcVm='vm-globomantics-web'
$srcDataDisk='disk-globomantics-data-01'
$gallery='gal_globomantics'; $imageDef='img-globomantics-web'

# Install the real application onto the source BEFORE freezing it into the image,
# so every successor boots running the actual workload — a FastAPI API behind
# nginx, with a browser frontend — not Module 1's placeholder page.
$appScript = Get-Content -Raw "$PSScriptRoot/../app/install-app.sh"
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $srcVm -CommandId 'RunShellScript' `
  -ScriptString $appScript
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $srcVm -CommandId 'RunShellScript' `
  -ScriptString 'systemctl is-active globomantics-api nginx; curl -fsS http://localhost/health; curl -fsS http://localhost/api/message'

# 0) Detach the Premium SSD v2 data disk BEFORE generalizing — Compute
#    Gallery image versions can't include Premium SSD v2 disks.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $srcVm -CommandId 'RunShellScript' `
  -ScriptString 'sudo sync && sudo umount /datadrive'
$vm = Get-AzVM -ResourceGroupName $rg -Name $srcVm
Remove-AzVMDataDisk -VM $vm -DataDiskNames $srcDataDisk
Update-AzVM -ResourceGroupName $rg -VM $vm

# 1) Generalize. Clears obvious machine identity, but doesn't guarantee every
#    secret/log/credential is gone — verify separately before relying on it.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $srcVm -CommandId 'RunShellScript' `
  -ScriptString 'sudo waagent -deprovision+user -force'
Stop-AzVM -ResourceGroupName $rg -Name $srcVm -Force
Set-AzVM  -ResourceGroupName $rg -Name $srcVm -Generalized

New-AzGallery -ResourceGroupName $rg -Name $gallery -Location $loc

# The SOURCE VM is a Trusted Launch VM, so the definition MUST be
# SecurityType=TrustedLaunch. TrustedLaunchSupported is only for a
# non-Trusted-Launch Gen2 source and fails image-version create with a
# "contains TrustedLaunch ... security data" Conflict. Security type is
# immutable: delete + recreate the definition if it already exists otherwise.
New-AzGalleryImageDefinition -ResourceGroupName $rg -GalleryName $gallery `
  -Name $imageDef -Location $loc -Publisher 'Globomantics' -Offer 'lob' -Sku 'ubuntu-24_04' `
  -OsType Linux -OsState Generalized -HyperVGeneration V2 `
  -Feature @(@{ Name='SecurityType'; Value='TrustedLaunch' })

$vm = Get-AzVM -ResourceGroupName $rg -Name $srcVm
$targetRegions = @(
  @{ Name='westus2'; ReplicaCount=2 },
  @{ Name='westus3'; ReplicaCount=1 }
)
New-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
  -GalleryImageDefinitionName $imageDef -Name '1.0.0' -Location $loc `
  -SourceImageId $vm.Id -TargetRegion $targetRegions

$ver = Get-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
  -GalleryImageDefinitionName $imageDef -Name '1.0.0'
$ver.ProvisioningState

# Successor from the image version (config-based New-AzVM). Security type is
# set EXPLICITLY, not left to whatever this subscription currently defaults
# new Gen2 VMs to. Attach the NIC in snet-web/nsg-globomantics-web before
# calling New-AzVM.
$img = $ver.Id
$vmCfg = New-AzVMConfig -VMName 'vm-globomantics-web-02' -VMSize 'Standard_D2ds_v5' -Zone '1' `
  | Set-AzVMSourceImage -Id $img `
  | Set-AzVMSecurityProfile -SecurityType 'TrustedLaunch' `
  | Set-AzVMUefi -EnableSecureBoot $true -EnableVtpm $true
# $vmCfg = Add-AzVMNetworkInterface -VM $vmCfg -Id $nic.Id
# New-AzVM -ResourceGroupName $rg -Location $loc -VM $vmCfg

# The successor's NIC also needs to join the ASG Module 3's rules target —
# New-AzVM has no ASG parameter, so this is a deliberate second step.
$nic = Get-AzNetworkInterface -ResourceGroupName $rg -Name 'nic-vm-globomantics-web-02'
$asg = Get-AzApplicationSecurityGroup -ResourceGroupName $rg -Name 'asg-globomantics-web'
$nic.IpConfigurations[0].ApplicationSecurityGroup = @($asg)
Set-AzNetworkInterface -NetworkInterface $nic
