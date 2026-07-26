<#
  Reference only — NOT part of this course's build (the VM stays
  private-only throughout). Shows why a Standard SKU public IP must be
  created as Static, not Dynamic.
  Azure PowerShell (Az) parity for 00-optional-public-ip-alternative.sh.
#>
#Requires -Modules Az.Network
$ErrorActionPreference = "Continue"   # the first call is expected to fail

$ResourceGroupName = "rg-globomantics-prod"
$Location          = "westus2"

# This fails — Standard SKU public IPs only support static allocation.
New-AzPublicIpAddress -ResourceGroupName $ResourceGroupName -Name "pip-example" `
  -Location $Location -Sku Standard -AllocationMethod Dynamic

# Corrected:
$ErrorActionPreference = "Stop"
New-AzPublicIpAddress -ResourceGroupName $ResourceGroupName -Name "pip-example" `
  -Location $Location -Sku Standard -AllocationMethod Static -Zone 1, 2, 3
