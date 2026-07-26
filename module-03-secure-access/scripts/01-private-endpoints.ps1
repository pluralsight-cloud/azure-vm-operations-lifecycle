#Requires -Modules Az.Network, Az.PrivateDns, Az.Storage, Az.KeyVault
<#
  Module 3, step 1 (optional) — Az parity for 01-private-endpoints.sh.
  Puts the LOB storage account and Key Vault behind PRIVATE ENDPOINTS in the
  web VNet for tenants whose policy forbids public network access. Run after
  00-prereqs has created the accounts. Safe to re-run.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"
$vnetName = "vnet-globomantics-prod"
$subnetName = "snet-web"

# --- one-time: allow private endpoints in the subnet + create Private DNS zones ---
$vnet = Get-AzVirtualNetwork -ResourceGroupName $rg -Name $vnetName
($vnet.Subnets | Where-Object { $_.Name -eq $subnetName }).PrivateEndpointNetworkPolicies = "Disabled"
Set-AzVirtualNetwork -VirtualNetwork $vnet | Out-Null

foreach ($zone in @("privatelink.blob.core.windows.net", "privatelink.vaultcore.azure.net")) {
  if (-not (Get-AzPrivateDnsZone -ResourceGroupName $rg -Name $zone -ErrorAction SilentlyContinue)) {
    New-AzPrivateDnsZone -ResourceGroupName $rg -Name $zone | Out-Null
    New-AzPrivateDnsVirtualNetworkLink -ResourceGroupName $rg -ZoneName $zone `
      -Name "link-$($zone.Split('.')[0])" -VirtualNetworkId $vnet.Id -EnableRegistration:$false | Out-Null
  }
}

# --- helper: create a private endpoint + DNS zone-group for one resource ---
function New-ResourcePrivateEndpoint {
  param($Name, $ResourceId, $GroupId, $DnsZone, $ZoneName)
  $vnet   = Get-AzVirtualNetwork -ResourceGroupName $rg -Name $vnetName
  $subnet = $vnet.Subnets | Where-Object { $_.Name -eq $subnetName }
  $conn   = New-AzPrivateLinkServiceConnection -Name "$Name-conn" -PrivateLinkServiceId $ResourceId -GroupId $GroupId
  New-AzPrivateEndpoint -ResourceGroupName $rg -Name $Name -Location $vnet.Location `
    -Subnet $subnet -PrivateLinkServiceConnection $conn | Out-Null
  $zoneObj = Get-AzPrivateDnsZone -ResourceGroupName $rg -Name $DnsZone
  $cfg     = New-AzPrivateDnsZoneConfig -Name $ZoneName -PrivateDnsZoneId $zoneObj.ResourceId
  New-AzPrivateDnsZoneGroup -ResourceGroupName $rg -PrivateEndpointName $Name `
    -Name "zg-$ZoneName" -PrivateDnsZoneConfig $cfg | Out-Null
}

# --- LOB storage account (blob) ---
$saId = (Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticslob).Id
New-ResourcePrivateEndpoint -Name pe-stglobomanticslob-blob -ResourceId $saId `
  -GroupId blob -DnsZone privatelink.blob.core.windows.net -ZoneName blob

# --- Key Vault (vault) ---
$kvId = (Get-AzKeyVault -ResourceGroupName $rg -VaultName kv-globomantics-lob).ResourceId
New-ResourcePrivateEndpoint -Name pe-kv-globomantics-lob -ResourceId $kvId `
  -GroupId vault -DnsZone privatelink.vaultcore.azure.net -ZoneName vault

# --- OPTIONAL: flow-log storage account (blob), only if the flow logs (02-restrict-network) must
# also deliver to a private-only account. Shares the same blob DNS zone. ---
# $safId = (Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticsflow).Id
# New-ResourcePrivateEndpoint -Name pe-stglobomanticsflow-blob -ResourceId $safId `
#   -GroupId blob -DnsZone privatelink.blob.core.windows.net -ZoneName blob

Write-Host "Private endpoints ready. In-VNet callers (the VM) now resolve these resources to their private IPs."
