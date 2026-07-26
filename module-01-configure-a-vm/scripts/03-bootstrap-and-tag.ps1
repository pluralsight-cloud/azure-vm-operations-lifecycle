<#
  Module 1, step 3 — bootstrap the bare VM, then tag it.
  Step 2 created a VM that boots but does nothing. Here we install nginx on it
  in-guest through the Azure agent (Run Command — no SSH, no inbound path), then
  add identifying tags. Both work on an already-created VM.
  Azure PowerShell (Az) parity for 03-bootstrap-and-tag.sh.
#>
#Requires -Modules Az.Compute, Az.Resources
$ErrorActionPreference = "Stop"

$ResourceGroupName = "rg-globomantics-prod"
$VMName            = "vm-globomantics-web"

# Bootstrap: install nginx + a health page, in-guest via the agent.
# (The Custom Script Extension is the tracked, re-appliable alternative;
# Run Command is the lighter one-shot used here.)
Invoke-AzVMRunCommand -ResourceGroupName $ResourceGroupName -VMName $VMName `
  -CommandId "RunShellScript" `
  -ScriptString "apt-get update && apt-get install -y nginx curl && echo 'Globomantics LOB API' > /var/www/html/index.html && systemctl enable --now nginx"

# Prove the bootstrap took, from inside the VM.
Invoke-AzVMRunCommand -ResourceGroupName $ResourceGroupName -VMName $VMName `
  -CommandId "RunShellScript" -ScriptString "curl -s http://localhost"

# The tracked alternative: the same install delivered as the Custom Script
# Extension. Unlike Run Command, this installs as a first-class extension ON the
# VM — it shows in the VM's state, re-applies on reimage, and re-runs when you
# change its settings. Put secrets (tokens, keyed URLs) in -ProtectedSettings.
# (nginx is already installed above, so this run reports it's already current —
# that idempotency is the point.)
$vmLocation = (Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName).Location
Set-AzVMExtension -ResourceGroupName $ResourceGroupName -VMName $VMName -Location $vmLocation `
  -Name "CustomScript" -Publisher "Microsoft.Azure.Extensions" `
  -ExtensionType "CustomScript" -TypeHandlerVersion "2.1" `
  -Settings @{ commandToExecute = "apt-get update && apt-get install -y nginx && echo 'Globomantics LOB API' > /var/www/html/index.html && systemctl enable --now nginx" } | Out-Null

# It's now tracked on the VM (Run Command leaves nothing behind).
Get-AzVMExtension -ResourceGroupName $ResourceGroupName -VMName $VMName |
  Select-Object Name, ProvisioningState

# Tags: identifying metadata. Unlike cloud-init, tags aren't create-time-only —
# set them any time.
$tags = @{ env = "prod"; app = "globomantics-lob"; owner = "lob-team"; costCenter = "CC-1001" }
$vm   = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName
Update-AzTag -ResourceId $vm.Id -Tag $tags -Operation Merge | Out-Null

(Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName).Tags

# -- From-birth alternative (not run here) ------------------------------------
# On a fresh build you'd bake bootstrap + tags into the create instead: pass
# -CustomData (cloud-init-web.yaml) to Set-AzVMOperatingSystem and set
# $vmConfig.Tags in step 2. cloud-init only runs on first boot, so it must ride
# in on the create; you'd verify it with Invoke-AzVMRunCommand ...
# -ScriptString "cloud-init status --wait".
