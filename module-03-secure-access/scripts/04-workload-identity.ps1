#Requires -Modules Az.Compute, Az.Storage, Az.KeyVault, Az.Resources
<#
  Module 3 — Az parity for 04-workload-identity.sh.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"

# These already exist (staged by 00-prereqs) — list them so it's clear this step
# grants access to pre-existing resources rather than creating storage/secrets.
Get-AzStorageAccount -ResourceGroupName $rg | Select-Object -ExpandProperty StorageAccountName
Get-AzKeyVault -ResourceGroupName $rg | Select-Object -ExpandProperty VaultName

# Confirm the target VM has a system-assigned identity to grant to. Module 1
# enabled this for the web VM.
(Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web).Identity

# Not every VM starts with one. vm-globomantics-jump has it OFF — check, then
# enable a system-assigned identity when it's missing. Enabling grants nothing
# on its own; the role assignment below is the separate step.
(Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-jump).Identity
$jumpVm = Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-jump
Update-AzVM -ResourceGroupName $rg -VM $jumpVm -IdentityType SystemAssigned | Out-Null

$objId = (Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web).Identity.PrincipalId
$saId  = (Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticslob).Id
New-AzRoleAssignment -ObjectId $objId -RoleDefinitionName "Storage Blob Data Reader" -Scope $saId | Out-Null

$kvId = (Get-AzKeyVault -ResourceGroupName $rg -VaultName kv-globomantics-lob).ResourceId
New-AzRoleAssignment -ObjectId $objId -RoleDefinitionName "Key Vault Secrets User" -Scope $kvId | Out-Null

# The commands below run INSIDE the VM (over Bastion), not on your machine — the
# identity's IMDS token endpoint is only reachable there. Install Az/CLI on the
# VM first if it isn't present (Windows: Install-Module Az; Ubuntu:
# curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash).
#
# From inside the VM (via Bastion): sign in as the managed identity and prove it.
# Connect-AzAccount -Identity
# Get-AzStorageBlob -Container lob-data -Context (New-AzStorageContext -StorageAccountName stglobomanticslob -UseConnectedAccount)
# Prove the secret is reachable WITHOUT printing its value.
# Get-AzKeyVaultSecret -VaultName kv-globomantics-lob -Name lob-api-key | Select-Object Name, Enabled
# Prove the boundary the other way — EXPECTED to FAIL with an authorization error.
# The identity has only a DATA-plane role, so this CONTROL-plane read is denied
# (data plane vs control plane). A 'ForbiddenByConnection' on Key Vault instead
# would be a NETWORK block, fixed with a private endpoint/approved network.
# Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticslob

# ---------------------------------------------------------------------------
# Quick contrast: a USER-ASSIGNED identity with a WRITE role. Everything above
# used the VM's system-assigned identity with read-only roles; this adds a
# reusable, standalone identity that can CREATE keys.
$uami = New-AzUserAssignedIdentity -ResourceGroupName $rg -Name id-globomantics-lob
$webVm = Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web
Update-AzVM -ResourceGroupName $rg -VM $webVm -IdentityType SystemAssignedUserAssigned `
  -IdentityId $uami.Id | Out-Null

# Key Vault Crypto Officer allows create + list keys (write), not just read.
New-AzRoleAssignment -ObjectId $uami.PrincipalId -RoleDefinitionName "Key Vault Crypto Officer" -Scope $kvId | Out-Null

# From inside the VM (via Bastion): sign in AS the user-assigned identity (its
# ClientId selects it), then create a key and list it back.
# Connect-AzAccount -Identity -AccountId $uami.ClientId
# Add-AzKeyVaultKey -VaultName kv-globomantics-lob -Name lob-signing-key -Destination Software
# Get-AzKeyVaultKey -VaultName kv-globomantics-lob
