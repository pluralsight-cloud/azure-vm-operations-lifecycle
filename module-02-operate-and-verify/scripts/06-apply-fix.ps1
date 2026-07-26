#Requires -Modules Az.Compute, Az.Network
<#
  Module 2 — fix each named cause with the smallest correct
  change (least invasive first), then re-prove health two ways.
  Azure PowerShell (Az) parity for 06-apply-fix.sh.
#>
$ErrorActionPreference = 'Stop'
$rg   = 'rg-globomantics-prod'
$vm   = 'vm-globomantics-web'
$jump = 'vm-globomantics-jump'
$nsgN = 'nsg-globomantics-web'
$jumpIp = '10.100.1.10'
$webIp  = '10.100.1.4'

# 1) NETWORK fix — more-specific allow at a lower priority number, scoped to the
#    client peer's IP.
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name $nsgN
Add-AzNetworkSecurityRuleConfig -NetworkSecurityGroup $nsg -Name 'AllowWebInbound' `
  -Priority 100 -Direction Inbound -Access Allow -Protocol Tcp `
  -SourceAddressPrefix "$jumpIp/32" -SourcePortRange '*' `
  -DestinationAddressPrefix '*' -DestinationPortRange 80
Set-AzNetworkSecurityGroup -NetworkSecurityGroup $nsg

# Verify right away — re-run the exact IP flow verify from 05-diagnose; it should now
# return Allow, naming AllowWebInbound instead of DenyWebInbound.
$nw    = Get-AzNetworkWatcher | Where-Object { $_.Location -eq (Get-AzResourceGroup $rg).Location } | Select-Object -First 1
$vmId  = (Get-AzVM -ResourceGroupName $rg -Name $vm).Id
Test-AzNetworkWatcherIPFlow -NetworkWatcher $nw -TargetVirtualMachineId $vmId `
  -Direction Inbound -Protocol TCP `
  -LocalIPAddress $webIp -LocalPort 80 -RemoteIPAddress $jumpIp -RemotePort '*'
# Expect: Allow, rule AllowWebInbound

# 2) SATURATION fix — first find what's eating the disk (sort / by size,
#    biggest first), then reclaim it and confirm. .Value[0].Message is the
#    readable script output.
(Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' `
  -ScriptString "df -h /; echo '--- largest space users under / ---'; sudo du -xah / 2>/dev/null | sort -rh | head -n 10").Value[0].Message

(Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' `
  -ScriptString 'rm -f /var/globomantics-balloon.img; df -h /').Value[0].Message

# 3) GUEST/APP fix — start nginx and confirm it's active.
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' `
  -ScriptString 'systemctl start nginx; systemctl is-active nginx'

# RE-PROVE #1 — TCP reachability from 02-confirm-health.
$nw    = Get-AzNetworkWatcher | Where-Object { $_.Location -eq (Get-AzResourceGroup $rg).Location } | Select-Object -First 1
$srcId = (Get-AzVM -ResourceGroupName $rg -Name $jump).Id
$dstId = (Get-AzVM -ResourceGroupName $rg -Name $vm).Id
Test-AzNetworkWatcherConnectivity -NetworkWatcher $nw -SourceId $srcId -DestinationId $dstId `
  -Protocol Tcp -DestinationPort 80 | Select-Object ConnectionStatus

# RE-PROVE #2 — application level: HTTP from the jump box (200 only when
# network, disk, and service are all healthy).
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $jump -CommandId 'RunShellScript' `
  -ScriptString "curl -s -o /dev/null -w '%{http_code}\n' http://$webIp"

# The rest of the toolkit.
Set-AzVM -ResourceGroupName $rg -Name $vm -Reapply     # keeps temp disk
Set-AzVM -ResourceGroupName $rg -Name $vm -Redeploy    # WIPES temp disk

# Resize.
Get-AzVMSize -ResourceGroupName $rg -VMName $vm
$vmObj = Get-AzVM -ResourceGroupName $rg -Name $vm
$vmObj.HardwareProfile.VmSize = 'Standard_D4ds_v5'
Update-AzVM -ResourceGroupName $rg -VM $vmObj
