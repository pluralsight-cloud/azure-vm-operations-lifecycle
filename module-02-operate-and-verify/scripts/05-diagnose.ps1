#Requires -Modules Az.Compute, Az.Network
<#
  Module 2 — localize failures to a fault class before touching
  anything. Three independent problems, one per fault class:
    1. Network     — DenyWebInbound blocks TCP 80 (staged in 00-prereqs)
    2. Saturation  — the OS disk is full            (staged below, first)
    3. Guest / app — nginx is stopped               (staged below, first)
  Azure PowerShell (Az) parity for 05-diagnose.sh.
#>
$ErrorActionPreference = 'Stop'
$rg   = 'rg-globomantics-prod'
$vm   = 'vm-globomantics-web'
$jump = 'vm-globomantics-jump'

# Resolve the two private IPs this diagnosis runs between, so nothing is a magic
# number: the web VM is the target on :80, the jump box is the client.
$webNicId  = (Get-AzVM -ResourceGroupName $rg -Name $vm).NetworkProfile.NetworkInterfaces[0].Id
$webIp     = (Get-AzNetworkInterface -ResourceGroupName $rg -Name (($webNicId -split '/')[-1])).IpConfigurations[0].PrivateIpAddress
$jumpNicId = (Get-AzVM -ResourceGroupName $rg -Name $jump).NetworkProfile.NetworkInterfaces[0].Id
$jumpIp    = (Get-AzNetworkInterface -ResourceGroupName $rg -Name (($jumpNicId -split '/')[-1])).IpConfigurations[0].PrivateIpAddress
# Expect: $webIp = 10.100.1.4  $jumpIp = 10.100.1.10

# --- ARRANGE (first): stage saturation + guest/app failures on top of the
#     network block from 00-prereqs. Run once, AFTER 04-monitor
#. Idempotent (balloon file only created if absent). ---
$arrange = @'
set -e
if [ ! -f /var/globomantics-balloon.img ]; then
  avail=$(df --output=avail -BM / | tail -1 | tr -dc "0-9")
  fill=$((avail - 300))
  [ "$fill" -gt 0 ] && fallocate -l "${fill}M" /var/globomantics-balloon.img
fi
systemctl stop nginx
'@
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' -ScriptString $arrange

# === DIAGNOSE (first) — name each cause, change nothing. ===

# 1) NETWORK — IP flow verify names the deciding NSG rule.
$nw   = Get-AzNetworkWatcher | Where-Object { $_.Location -eq (Get-AzResourceGroup $rg).Location } | Select-Object -First 1
$vmId = (Get-AzVM -ResourceGroupName $rg -Name $vm).Id
Test-AzNetworkWatcherIPFlow -NetworkWatcher $nw -TargetVirtualMachineId $vmId `
  -Direction Inbound -Protocol TCP `
  -LocalIPAddress $webIp -LocalPort 80 -RemoteIPAddress $jumpIp -RemotePort '*'

# Effective NSG on the NIC.
$nicId   = (Get-AzVM -ResourceGroupName $rg -Name $vm).NetworkProfile.NetworkInterfaces[0].Id
$nicName = ($nicId -split '/')[-1]
Get-AzEffectiveNetworkSecurityGroup -NetworkInterfaceName $nicName -ResourceGroupName $rg

# 2) SATURATION — in-guest snapshot; df now shows the disk essentially full.
#    .Value[0].Message is the readable script output (vs the full result object).
(Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' `
  -ScriptString 'uptime; free -m; df -h /; dmesg | tail -20').Value[0].Message

# 3) GUEST / APP — is nginx running and listening on :80?
(Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' `
  -ScriptString "systemctl is-active nginx; ss -tlnp | grep ':80 ' || echo 'nothing listening on :80'").Value[0].Message
