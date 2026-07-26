#Requires -Modules Az.Network
<#
  Module 3 — Az parity for 02-restrict-network.sh.
  Closes the default AllowVNetInBound gap (priority 65000) with explicit
  VNet-scoped denies, and scopes SSH to the AzureBastionSubnet only.
#>
$ErrorActionPreference = "Stop"
$rg = "rg-globomantics-prod"; $loc = "westus2"

# VNet flow logs (at the end of this script) are emitted through the
# Microsoft.Insights provider, so it must be registered in the subscription
# first. One-time and idempotent. Shown here (not hidden in prereqs) because a
# "flow log won't create" error almost always traces back to an unregistered
# provider.
Register-AzResourceProvider -ProviderNamespace Microsoft.Insights | Out-Null

$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Remove-AzNetworkSecurityRuleConfig -Name DenyWebInbound  | Set-AzNetworkSecurityGroup | Out-Null
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Remove-AzNetworkSecurityRuleConfig -Name AllowWebInbound | Set-AzNetworkSecurityGroup | Out-Null

# The web VM left Module 1 as a plain VM (no ASG). Create the ASG here, with the
# rules that target it, then add the web VM's NIC — a rule whose destination is
# an ASG matches nothing until the NIC is a member.
$webAsg = New-AzApplicationSecurityGroup -ResourceGroupName $rg -Location $loc -Name asg-globomantics-web -Force
$webVm  = Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-web
$webNic = Get-AzNetworkInterface -ResourceGroupName $rg -Name ($webVm.NetworkProfile.NetworkInterfaces[0].Id.Split('/')[-1])
$webNic.IpConfigurations[0].ApplicationSecurityGroup = @($webAsg)
Set-AzNetworkInterface -NetworkInterface $webNic | Out-Null
# Same pattern for the client peer — the SOURCE end of the ASG-to-ASG rule.
# Create the clients ASG here too and add the jump VM's NIC to it.
$clientsAsg = New-AzApplicationSecurityGroup -ResourceGroupName $rg -Location $loc -Name asg-globomantics-clients -Force
$jumpVm  = Get-AzVM -ResourceGroupName $rg -Name vm-globomantics-jump
$jumpNic = Get-AzNetworkInterface -ResourceGroupName $rg -Name ($jumpVm.NetworkProfile.NetworkInterfaces[0].Id.Split('/')[-1])
$jumpNic.IpConfigurations[0].ApplicationSecurityGroup = @($clientsAsg)
Set-AzNetworkInterface -NetworkInterface $jumpNic | Out-Null
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Add-AzNetworkSecurityRuleConfig -Name AllowWebFromClients -Priority 100 -Direction Inbound -Access Allow `
  -Protocol Tcp -SourceApplicationSecurityGroup $clientsAsg -DestinationApplicationSecurityGroup $webAsg `
  -SourcePortRange * -DestinationPortRange 80 | Set-AzNetworkSecurityGroup | Out-Null

# Bastion is the ONLY approved SSH source — scoped to the AzureBastionSubnet
# address range, not a raw VNet allow.
$bastionSubnet = Get-AzVirtualNetworkSubnetConfig -Name AzureBastionSubnet `
  -VirtualNetwork (Get-AzVirtualNetwork -ResourceGroupName $rg -Name vnet-globomantics-prod)
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Add-AzNetworkSecurityRuleConfig -Name AllowSshFromBastion -Priority 110 -Direction Inbound -Access Allow `
  -Protocol Tcp -SourceAddressPrefix $bastionSubnet.AddressPrefix -DestinationApplicationSecurityGroup $webAsg `
  -SourcePortRange * -DestinationPortRange 22 | Set-AzNetworkSecurityGroup | Out-Null

$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Add-AzNetworkSecurityRuleConfig -Name DenySshFromInternet -Priority 300 -Direction Inbound -Access Deny `
  -Protocol Tcp -SourceAddressPrefix Internet -DestinationAddressPrefix * -SourcePortRange * -DestinationPortRange 22 `
  | Set-AzNetworkSecurityGroup | Out-Null

# CRITICAL: the default AllowVNetInBound rule (priority 65000) still lets any
# VNet resource reach 80/22 unless overridden. These explicit denies close
# that gap while still losing priority to the named allows above them.
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Add-AzNetworkSecurityRuleConfig -Name DenyWebFromOtherVNet -Priority 200 -Direction Inbound -Access Deny `
  -Protocol Tcp -SourceAddressPrefix VirtualNetwork -DestinationApplicationSecurityGroup $webAsg `
  -SourcePortRange * -DestinationPortRange 80 | Set-AzNetworkSecurityGroup | Out-Null
$nsg = Get-AzNetworkSecurityGroup -ResourceGroupName $rg -Name nsg-globomantics-web
$nsg | Add-AzNetworkSecurityRuleConfig -Name DenySshFromOtherVNet -Priority 210 -Direction Inbound -Access Deny `
  -Protocol Tcp -SourceAddressPrefix VirtualNetwork -DestinationApplicationSecurityGroup $webAsg `
  -SourcePortRange * -DestinationPortRange 22 | Set-AzNetworkSecurityGroup | Out-Null

$nw   = Get-AzNetworkWatcher -Location $loc
$vnet = Get-AzVirtualNetwork -ResourceGroupName $rg -Name vnet-globomantics-prod
$sa   = Get-AzStorageAccount -ResourceGroupName $rg -Name stglobomanticsflow
$ws   = Get-AzOperationalInsightsWorkspace -ResourceGroupName $rg -Name law-globomantics
New-AzNetworkWatcherFlowLog -NetworkWatcher $nw -Name fl-globomantics-vnet `
  -TargetResourceId $vnet.Id -StorageId $sa.Id -Enabled $true `
  -EnableTrafficAnalytics -TrafficAnalyticsWorkspaceId $ws.ResourceId `
  -TrafficAnalyticsWorkspaceGUID $ws.CustomerId -TrafficAnalyticsWorkspaceLocation $loc | Out-Null
