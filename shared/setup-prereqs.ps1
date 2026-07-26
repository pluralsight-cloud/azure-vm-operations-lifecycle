#Requires -Modules Az.Resources, Az.Network
<#
  Shared prerequisites for the Azure VM Operations and Lifecycle course.
  Creates the resource group and virtual network every module reuses.
  Run this once, before Module 1. Safe to re-run.

  Azure PowerShell (Az) parity for setup-prereqs.sh. Sign in first:
    Connect-AzAccount
    Set-AzContext -Subscription "<name-or-id>"
#>
$ErrorActionPreference = "Stop"

$Location            = "westus2"
$ResourceGroupName   = "rg-globomantics-prod"
$VNetName            = "vnet-globomantics-prod"
$VNetPrefix          = "10.100.0.0/16"
$WebSubnetName       = "snet-web"
$WebSubnetPrefix     = "10.100.1.0/24"
$BastionSubnetPrefix = "10.100.2.0/26"   # reserved for a later module (Azure Bastion)

New-AzResourceGroup -Name $ResourceGroupName -Location $Location -Force | Out-Null

$webSubnet = New-AzVirtualNetworkSubnetConfig -Name $WebSubnetName -AddressPrefix $WebSubnetPrefix
# AzureBastionSubnet must use this exact name.
$bastionSubnet = New-AzVirtualNetworkSubnetConfig -Name "AzureBastionSubnet" -AddressPrefix $BastionSubnetPrefix

New-AzVirtualNetwork -ResourceGroupName $ResourceGroupName -Name $VNetName -Location $Location `
  -AddressPrefix $VNetPrefix -Subnet $webSubnet, $bastionSubnet | Out-Null

Write-Host "Prerequisites ready: $ResourceGroupName / $VNetName ($Location)"
