#Requires -Modules Az.Compute, Az.Monitor
<#
  Module 2 — monitor before it fails.
  Azure PowerShell (Az) parity for 04-monitor.sh.
#>
$ErrorActionPreference = 'Stop'
$rg    = 'rg-globomantics-prod'
$vm    = 'vm-globomantics-web'
$dcr   = 'dcr-globomantics-linux'
$dcra  = 'dcra-globomantics-web'
$alert = 'alert-globomantics-cpu'
$vmId  = (Get-AzVM -ResourceGroupName $rg -Name $vm).Id

# Install the Azure Monitor Agent.
Set-AzVMExtension -ResourceGroupName $rg -VMName $vm `
  -Name 'AzureMonitorLinuxAgent' -Publisher 'Microsoft.Azure.Monitor' `
  -ExtensionType 'AzureMonitorLinuxAgent' -TypeHandlerVersion '1.0' `
  -EnableAutomaticUpgrade $true

# Associate the pre-built DCR.
$dcrId = (Get-AzDataCollectionRule -ResourceGroupName $rg -Name $dcr).Id
New-AzDataCollectionRuleAssociation -AssociationName $dcra -ResourceUri $vmId -DataCollectionRuleId $dcrId

# Platform metric.
Get-AzMetric -ResourceId $vmId -MetricName 'Percentage CPU' -TimeGrain 00:01:00 -AggregationType Average

# Metric alert on CPU > 80%.
$cond = New-AzMetricAlertRuleV2Criteria -MetricName 'Percentage CPU' `
  -TimeAggregation Average -Operator GreaterThan -Threshold 80
Add-AzMetricAlertRuleV2 -Name $alert -ResourceGroupName $rg `
  -WindowSize 00:05:00 -Frequency 00:01:00 -TargetResourceId $vmId `
  -Condition $cond -Severity 3

# Drive load via Run Command. Run past the alert's 5-minute window and match
# workers to the vCPU count so the average actually clears 80% (single-quoted so
# $(nproc) is evaluated in-guest, not locally).
Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId 'RunShellScript' `
  -ScriptString 'export DEBIAN_FRONTEND=noninteractive; command -v stress >/dev/null || sudo apt-get install -y stress; stress --cpu $(nproc) --timeout 360'
