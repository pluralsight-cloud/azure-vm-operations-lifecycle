<#
  Module 1, step 4 — verify the VM matches intent: two different proofs,
  the control plane's view and an in-guest check it can't see.
  Azure PowerShell (Az) parity for 04-verify-configuration.sh.
#>
#Requires -Modules Az.Compute, Az.Network
$ErrorActionPreference = "Stop"

$ResourceGroupName = "rg-globomantics-prod"
$VMName            = "vm-globomantics-web"

# Control-plane proof. In the CLI you'd read the raw `az vm show -d` JSON first,
# then focus it with --query; in PowerShell the result is already an object, so
# we go straight to the fields that prove intent.
$vm     = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -Status
$nicId  = $vm.NetworkProfile.NetworkInterfaces[0].Id
$nic    = Get-AzNetworkInterface -ResourceId $nicId
$ipConf = $nic.IpConfigurations[0]

[PSCustomObject]@{
  power      = ($vm.Statuses | Where-Object Code -like "PowerState/*").DisplayStatus
  prov       = ($vm.Statuses | Where-Object Code -like "ProvisioningState/*").DisplayStatus
  size       = $vm.HardwareProfile.VmSize
  sec        = $vm.SecurityProfile.SecurityType
  secureBoot = $vm.SecurityProfile.UefiSettings.SecureBootEnabled
  vtpm       = $vm.SecurityProfile.UefiSettings.VTpmEnabled
  identity   = $vm.Identity.Type
  dataDisks  = $vm.StorageProfile.DataDisks | Select-Object Lun, Caching, @{Name = 'sku'; Expression = { $_.ManagedDisk.StorageAccountType } }
  privateIp  = $ipConf.PrivateIpAddress
  publicIp   = $ipConf.PublicIpAddress
} | Format-List

# In-guest proof — control-plane state can't see inside the VM, so this is
# a separate check.
Invoke-AzVMRunCommand -ResourceGroupName $ResourceGroupName -VMName $VMName `
  -CommandId "RunShellScript" -ScriptString "systemctl is-active nginx"
