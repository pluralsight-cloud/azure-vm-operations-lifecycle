#Requires -Modules Az.Compute
<#
  Module 4 — Az parity for 02-power-transitions.sh.
#>
$ErrorActionPreference = 'Stop'
$rg = 'rg-globomantics-prod'; $vm = 'vm-globomantics-web'; $scratch = 'vm-globomantics-scratch'

# NOTE: Stop-AzVM DEALLOCATES by default (opposite of 'az vm stop').
# -StayProvisioned = power off but keep the VM allocated (the 'az vm stop' equivalent).
Stop-AzVM -ResourceGroupName $rg -Name $vm -StayProvisioned -Force   # stopped (allocated) — still billed
Stop-AzVM -ResourceGroupName $rg -Name $vm -Force                    # deallocated — compute billing stops

(Get-AzVM -ResourceGroupName $rg -Name $vm -Status).Statuses |
  Where-Object Code -like 'PowerState/*' | Select-Object -ExpandProperty Code

Start-AzVM   -ResourceGroupName $rg -Name $vm
Restart-AzVM -ResourceGroupName $rg -Name $vm

Remove-AzVM  -ResourceGroupName $rg -Name $scratch -Force
