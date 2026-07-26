<#
  Module 1, step 1 — confirm the size and image before creating anything.
  Azure PowerShell (Az) parity for 01-confirm-size-and-image.sh.
#>
#Requires -Modules Az.Compute
$ErrorActionPreference = "Stop"

$Location = "westus2"
$Size     = "Standard_D2ds_v5"

# Confirm the size exists in this region, with vCPU/RAM.
Get-AzVMSize -Location $Location |
  Where-Object Name -eq $Size |
  Select-Object Name, NumberOfCores, @{Name = 'MemoryGB'; Expression = { $_.MemoryInMB / 1024 } }

# Confirm the Ubuntu 24.04 LTS image is Gen2 (Trusted-Launch-capable).
$latest = Get-AzVMImage -Location $Location -PublisherName Canonical -Offer ubuntu-24_04-lts -Skus server |
  Sort-Object -Property Version -Descending | Select-Object -First 1

Get-AzVMImage -Location $Location -PublisherName Canonical -Offer ubuntu-24_04-lts -Skus server -Version $latest.Version |
  Select-Object -ExpandProperty HyperVGeneration
