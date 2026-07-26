#Requires -Modules Az.Compute
<#
  Module 2 — below-the-OS diagnostics.
  Azure PowerShell (Az) parity for 03-boot-diagnostics.sh.
#>
$ErrorActionPreference = 'Stop'
$rg = 'rg-globomantics-prod'
$vm = 'vm-globomantics-web'

# Enable managed boot diagnostics (no storage account).
$vmObj = Get-AzVM -ResourceGroupName $rg -Name $vm
Set-AzVMBootDiagnostic -VM $vmObj -Enable
Update-AzVM -ResourceGroupName $rg -VM $vmObj

# Retrieve boot diagnostics data (serial log / screenshot) to the current folder.
Get-AzVMBootDiagnosticsData -ResourceGroupName $rg -Name $vm -Linux -LocalPath (Get-Location)

# --- Break-glass credential for the Serial Console ---
# The Serial Console drops you at the guest's login: prompt, which needs a LOCAL
# username + password. A key-only VM has no local password, so login fails with
# a password prompt you can't answer. Create a break-glass account out-of-band
# with Run Command (works even when SSH is down). Set $breakglassPw first — do
# NOT hard-code a password in this file:  $breakglassPw = '<StrongPassword>'
$script = "useradd -m -s /bin/bash breakglass 2>/dev/null; echo `"breakglass:$breakglassPw`" | chpasswd; usermod -aG sudo breakglass"
Invoke-AzVMRunCommand -ResourceGroupName $rg -Name $vm -CommandId 'RunShellScript' -ScriptString $script

# --- Serial Console is a CLI extension command (no Az PowerShell cmdlet); the
#     serial-console extension auto-installs on first use. Log in as
#     'breakglass', then run journalctl -b and ip a. Exit with Ctrl + ] then q.
az serial-console connect -g $rg -n $vm
