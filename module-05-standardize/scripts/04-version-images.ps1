#requires -Modules Az.Compute, Az.Resources

$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'; $gallery='gal_globomantics'; $imageDef='img-globomantics-web'
$builderVm='vm-globomantics-web-03'

# 1) web-03 is the BUILDER for 1.1.0 — vm-globomantics-web was already
#    generalized in 02-capture-image and can't be restarted to take a real patch.
#
#    The change itself is a deterministic BASELINE CONFIG update, not a
#    package upgrade: "--only-upgrade nginx" isn't guaranteed to find a newer
#    package on any given day, and a package bump is a PATCH by
#    this module's own versioning rule, not the MINOR bump 1.1.0 represents.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $builderVm -CommandId 'RunShellScript' `
  -ScriptString "echo 'baseline=1.1.0' | sudo tee /var/www/html/version && sudo nginx -t"
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $builderVm -CommandId 'RunShellScript' `
  -ScriptString 'curl -fsS http://localhost/version; systemctl is-active nginx'

# 2) Generalize the BUILDER.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $builderVm -CommandId 'RunShellScript' `
  -ScriptString 'sudo waagent -deprovision+user -force'
Stop-AzVM -ResourceGroupName $rg -Name $builderVm -Force
Set-AzVM  -ResourceGroupName $rg -Name $builderVm -Generalized

$vm = Get-AzVM -ResourceGroupName $rg -Name $builderVm
$targetRegions = @( @{Name='westus2';ReplicaCount=2}, @{Name='westus3';ReplicaCount=1} )

# 3) Patched image version 1.1.0, captured from the now-generalized builder.
New-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
  -GalleryImageDefinitionName $imageDef -Name '1.1.0' -Location 'westus2' `
  -SourceImageId $vm.Id -TargetRegion $targetRegions

# Exclude 1.0.0 from 'latest' without deleting it.
Update-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
  -GalleryImageDefinitionName $imageDef -Name '1.0.0' `
  -PublishingProfileExcludeFromLatest  

# 3.5) From here on, deploy from ONE params file instead of loose parameters,
#      so later steps verify against the exact same desired state this used.
$img110 = (Get-AzGalleryImageVersion -ResourceGroupName $rg -GalleryName $gallery `
           -GalleryImageDefinitionName $imageDef -Name '1.1.0').Id
$sshKey = Get-Content ~/.ssh/id_rsa.pub -Raw
@"
using none
param location = 'westus2'
param vmSize = 'Standard_D2ds_v5'
param zone = '1'
param dataStorageAccountName = 'stglobomanticslob'
param dataKeyVaultName = 'kv-globomantics-lob'
param vmName = 'vm-globomantics-web-04'
param imageVersionId = '$img110'
param adminPublicKey = '$sshKey'
param dataDiskMode = 'none'
param baselineVersion = '1.1.0'
"@ | Set-Content -Path './vm-globomantics-prod.bicepparam'

# 4) Version the TEMPLATE too, not just the image — a tagged commit, checked
#    out by name, so "1.1.0" pins an exact Bicep file, not whatever is on disk.
#    The params file above goes in the SAME commit, so the tag captures both.
git add vm-globomantics.bicep vm-globomantics-prod.bicepparam
git commit -m 'Publish VM baseline 1.1.0'
git tag vm-template-1.1.0
$taggedPath = Join-Path $env:TEMP 'vm-globomantics-1.1.0.bicep'
git show vm-template-1.1.0:vm-globomantics.bicep | Out-File -FilePath $taggedPath -Encoding utf8
$diff = Compare-Object (Get-Content vm-globomantics.bicep) (Get-Content $taggedPath)
if ($diff) { throw 'Tagged template does not match file on disk' }
Write-Host "template matches tag vm-template-1.1.0"

# Deploy from the TAGGED template checkout — every deployment from here on
# runs from that same tagged checkout.
New-AzResourceGroupDeployment -ResourceGroupName $rg -TemplateFile $taggedPath `
  -TemplateParameterFile './vm-globomantics-prod.bicepparam' 