#Requires -Modules Az.Resources, Az.Compute, Az.Network, Az.OperationalInsights
<#
  Module 2, step 0 — Az parity for 00-prereqs.sh.
  Pre-builds this module's helpers (run once, after Module 1's build):
    - vm-globomantics-jump       a small PRIVATE helper VM (static IP
                                 10.100.1.10) used ONLY as a reachability test
                                 source
    - the Network Watcher agent on the jump VM
    - DenyWebInbound on nsg-globomantics-web (the deliberate failure to diagnose)
    - law-globomantics           a Log Analytics workspace, and
    - dcr-globomantics-linux     a Data Collection Rule (Syslog + perf counters)
                                 the monitoring step (04-monitor) associates.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"; $loc = "westus2"
$vnetName = "vnet-globomantics-prod"; $subnetName = "snet-web"
$webVm = "vm-globomantics-web"; $webNsg = "nsg-globomantics-web"
$jump = "vm-globomantics-jump"; $jumpNic = "nic-globomantics-jump"; $jumpIp = "10.100.1.10"
$law = "law-globomantics"; $dcr = "dcr-globomantics-linux"

# --- Inherited from Module 1: verify, don't silently assume ---
if (-not (Get-AzVM -ResourceGroupName $rg -Name $webVm -ErrorAction SilentlyContinue)) { throw "MISSING: $webVm (build Module 1 first)" }
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name $webNsg -ErrorAction SilentlyContinue
if (-not $nsg) { throw "MISSING: $webNsg (build Module 1 first)" }

# --- The jump box's NIC: static private IP ---
if (-not (Get-AzNetworkInterface -ResourceGroupName $rg -Name $jumpNic -ErrorAction SilentlyContinue)) {
  $vnet = Get-AzVirtualNetwork -ResourceGroupName $rg -Name $vnetName
  $subnet = Get-AzVirtualNetworkSubnetConfig -VirtualNetwork $vnet -Name $subnetName
  $ipcfg = New-AzNetworkInterfaceIpConfig -Name ipconfig1 -SubnetId $subnet.Id -PrivateIpAddress $jumpIp
  New-AzNetworkInterface -ResourceGroupName $rg -Name $jumpNic -Location $loc -IpConfiguration $ipcfg | Out-Null
}

# --- The jump VM itself: private, key auth, using the NIC above ---
if (-not (Get-AzVM -ResourceGroupName $rg -Name $jump -ErrorAction SilentlyContinue)) {
  $nic = Get-AzNetworkInterface -ResourceGroupName $rg -Name $jumpNic
  $cred = New-Object System.Management.Automation.PSCredential('globomanticsadmin', (ConvertTo-SecureString 'key-auth-only' -AsPlainText -Force))
  $vmConfig = New-AzVMConfig -VMName $jump -VMSize Standard_B1s |
    Set-AzVMOperatingSystem -Linux -ComputerName $jump -Credential $cred -DisablePasswordAuthentication |
    Set-AzVMSourceImage -PublisherName Canonical -Offer ubuntu-24_04-lts -Skus server -Version latest |
    Add-AzVMNetworkInterface -Id $nic.Id
  Add-AzVMSshPublicKey -VM $vmConfig -KeyData (Get-Content "$HOME/.ssh/id_rsa.pub" -Raw) -Path "/home/globomanticsadmin/.ssh/authorized_keys" | Out-Null
  New-AzVM -ResourceGroupName $rg -Location $loc -VM $vmConfig | Out-Null
}

# --- Network Watcher agent on the SOURCE VM only ---
Set-AzVMExtension -ResourceGroupName $rg -VMName $jump -Name NetworkWatcherAgentLinux `
  -Publisher Microsoft.Azure.NetworkWatcher -ExtensionType NetworkWatcherAgentLinux -TypeHandlerVersion 1.4 -Location $loc | Out-Null

# --- The deliberate failure this module diagnoses: deny TCP 80 inbound ---
if (-not ($nsg.SecurityRules | Where-Object Name -eq DenyWebInbound)) {
  Add-AzNetworkSecurityRuleConfig -NetworkSecurityGroup $nsg -Name DenyWebInbound -Priority 200 `
    -Direction Inbound -Access Deny -Protocol Tcp -SourcePortRange * -DestinationPortRange 80 `
    -SourceAddressPrefix * -DestinationAddressPrefix * | Out-Null
  $nsg | Set-AzNetworkSecurityGroup | Out-Null
}

# --- Monitoring destinations for the monitoring step (04-monitor): a Log Analytics
#     workspace and a DCR (Syslog + Linux perf counters). The DCR is created
#     via the az CLI rule-file, which is far terser than the Az cmdlets. ---
$ws = Get-AzOperationalInsightsWorkspace -ResourceGroupName $rg -Name $law -ErrorAction SilentlyContinue
if (-not $ws) {
  $ws = New-AzOperationalInsightsWorkspace -ResourceGroupName $rg -Name $law -Location $loc
}
$lawId = $ws.ResourceId

if (-not (az monitor data-collection rule show -g $rg -n $dcr 2>$null)) {
  $dcrFile = New-TemporaryFile
  @"
{
  "properties": {
    "dataSources": {
      "performanceCounters": [
        { "name": "perfCounters", "streams": ["Microsoft-Perf"], "samplingFrequencyInSeconds": 60,
          "counterSpecifiers": ["Processor(*)\\% Processor Time","Memory(*)\\% Used Memory","Logical Disk(*)\\% Used Space"] }
      ],
      "syslog": [
        { "name": "syslogBase", "streams": ["Microsoft-Syslog"], "facilityNames": ["*"],
          "logLevels": ["Warning","Error","Critical","Alert","Emergency"] }
      ]
    },
    "destinations": { "logAnalytics": [ { "workspaceResourceId": "$lawId", "name": "law-dest" } ] },
    "dataFlows": [ { "streams": ["Microsoft-Perf","Microsoft-Syslog"], "destinations": ["law-dest"] } ]
  }
}
"@ | Set-Content -Path $dcrFile -Encoding utf8
  az monitor data-collection rule create -g $rg -n $dcr -l $loc --rule-file $dcrFile -o none
  Remove-Item $dcrFile -Force
}

Write-Host "Module 2 prerequisites ready: $jump ($jumpIp); DenyWebInbound staged on $webNsg."
Write-Host "Monitoring destinations ready: $law + $dcr (Syslog + perf counters) for step 3."
