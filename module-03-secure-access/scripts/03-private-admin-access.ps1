#Requires -Modules Az.Network
<#
  Module 3 — Az parity for 03-private-admin-access.sh.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"

$pip  = New-AzPublicIpAddress -ResourceGroupName $rg -Name pip-bastion -Location westus2 -Sku Standard -AllocationMethod Static
$vnet = Get-AzVirtualNetwork -ResourceGroupName $rg -Name vnet-globomantics-prod
# -EnableTunneling is required for the native-client SSH path.
New-AzBastion -ResourceGroupName $rg -Name bastion-globomantics -PublicIpAddress $pip `
  -VirtualNetwork $vnet -Sku Standard -EnableTunneling | Out-Null

