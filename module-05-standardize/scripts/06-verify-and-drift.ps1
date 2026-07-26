#requires -Modules Az.Compute, Az.Resources, Az.Storage, Az.Network
<#
  Module 5 — Az parity for 06-verify-and-drift.sh.
#>
$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'; $vmName='vm-globomantics-web-04'
$storageAccount='stglobomanticslob'; $keyVault='kv-globomantics-lob'; $jumpVm='vm-globomantics-jump'

$vm = Get-AzVM -ResourceGroupName $rg -Name $vmName
[pscustomobject]@{
  size      = $vm.HardwareProfile.VmSize
  sec       = $vm.SecurityProfile.SecurityType
  img       = $vm.StorageProfile.ImageReference.Id
  identity  = $vm.Identity.Type
  tags      = $vm.Tags
  dataDisks = $vm.StorageProfile.DataDisks | Select-Object Lun,
                @{n='sku';e={$_.ManagedDisk.StorageAccountType}}, Caching
} | ConvertTo-Json -Depth 5

# mokutil must be pre-installed in the source image; it isn't there by default.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vmName -CommandId 'RunShellScript' `
  -ScriptString 'systemctl is-active nginx; systemctl is-active globomantics-api; mokutil --sb-state 2>/dev/null; curl -fsS http://localhost/health; curl -fsS http://localhost/api/message; curl -fsS http://localhost/version; mountpoint /datadrive; cat /datadrive/marker.txt'

# Identity + RBAC check — THIS VM's own role assignments across BOTH of
# Module 3's grants, not ones inherited from an earlier successor's identity.
$storageId = (Get-AzStorageAccount -ResourceGroupName $rg -Name $storageAccount).Id
$kvId = (Get-AzKeyVault -ResourceGroupName $rg -VaultName $keyVault).ResourceId
Get-AzRoleAssignment -ObjectId $vm.Identity.PrincipalId -Scope $storageId |
  Select-Object RoleDefinitionName
Get-AzRoleAssignment -ObjectId $vm.Identity.PrincipalId -Scope $kvId |
  Select-Object RoleDefinitionName

# Prove the grant actually works end to end — same identity, same command as
# Module 3, run again from this brand-new successor.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vmName -CommandId 'RunShellScript' `
  -ScriptString "az login --identity -o none; az keyvault secret show --vault-name $keyVault --name lob-api-key --query '{name:name, enabled:attributes.enabled}' -o json"

# Network path check — from the private admin jump box Module 3 set up.
Test-AzNetworkWatcherConnectivity -ResourceGroupName $rg `
  -SourceId (Get-AzVM -ResourceGroupName $rg -Name $jumpVm).Id `
  -DestinationId $vm.Id -DestinationPort 80

# Drift check against the SAME tagged template checkout used since 04-version-images —
# run BEFORE and AFTER a manual, HARMLESS portal change: editing the
# template-managed baselineVersion tag. (Disabling the system-assigned
# identity instead would delete its backing principal and orphan the two
# role assignments above — a real cleanup problem, not a clean teaching moment.)
$templatePath = Join-Path $env:TEMP 'vm-globomantics-1.1.0.bicep'
New-AzResourceGroupDeployment -ResourceGroupName $rg -TemplateFile $templatePath `
  -WhatIf -TemplateParameterFile './vm-globomantics-prod.bicepparam'  

# ... manually change the baselineVersion tag to '9.9.9' in the portal, then:
New-AzResourceGroupDeployment -ResourceGroupName $rg -TemplateFile $templatePath `
  -WhatIf -TemplateParameterFile './vm-globomantics-prod.bicepparam'   