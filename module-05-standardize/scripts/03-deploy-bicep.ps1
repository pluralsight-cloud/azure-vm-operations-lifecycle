#requires -Modules Az.Resources, Az.Compute
<#
  Module 5 — Az parity for 03-deploy-bicep.sh.
  Bicep deploys identically from PowerShell via New-AzResourceGroupDeployment.
#>
$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'; $gallery='gal_globomantics'; $imageDef='img-globomantics-web'
$img = (Get-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
        -GalleryImageDefinitionName $imageDef -Name '1.0.0').Id

New-AzResourceGroupDeployment -ResourceGroupName $rg -TemplateFile 'vm-globomantics.bicep' `
  -WhatIf `
  -vmName 'vm-globomantics-web-03' -imageVersionId $img `
  -adminPublicKey (Get-Content ~/.ssh/id_rsa.pub -Raw)

New-AzResourceGroupDeployment -ResourceGroupName $rg -TemplateFile 'vm-globomantics.bicep' `
  -vmName 'vm-globomantics-web-03' -imageVersionId $img `
  -adminPublicKey (Get-Content ~/.ssh/id_rsa.pub -Raw)

(Get-AzVM -ResourceGroupName $rg -Name 'vm-globomantics-web-03').SecurityProfile.SecurityType
