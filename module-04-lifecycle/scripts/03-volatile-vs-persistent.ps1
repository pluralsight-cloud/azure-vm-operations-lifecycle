#Requires -Modules Az.Compute
<#
  Module 4 — Az parity for 03-volatile-vs-persistent.sh.
#>
$ErrorActionPreference = 'Stop'
$rg = 'rg-globomantics-prod'; $vm = 'vm-globomantics-web'

Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId RunShellScript `
  -ScriptString 'echo proof-$(date +%s) | sudo tee /mnt/marker.txt; cat /mnt/marker.txt'
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId RunShellScript `
  -ScriptString 'echo proof-$(date +%s) | sudo tee /datadrive/marker.txt; cat /datadrive/marker.txt'

Stop-AzVM  -ResourceGroupName $rg -Name $vm -Force
Start-AzVM -ResourceGroupName $rg -Name $vm

Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId RunShellScript `
  -ScriptString "ls -l /mnt/marker.txt 2>&1 || echo 'TEMP DISK WIPED (expected)'; cat /datadrive/marker.txt"
