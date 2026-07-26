<#
  Module 1, step 2 — create the VM with identity, network controls, and
  storage. This is a BARE create: no bootstrap, no tags — the VM boots but does
  nothing yet. Bootstrapping (nginx) and tags are step 3.

  Azure PowerShell (Az) parity for 02-create-vm.sh. This is the longer,
  object-based Az PowerShell equivalent of the single `az vm create` in the
  Bash script — Az PowerShell has no single cmdlet that does all of this at
  once. 
#>
#Requires -Modules Az.Compute, Az.Network
$ErrorActionPreference = "Stop"

$ResourceGroupName = "rg-globomantics-prod"
$Location          = "westus2"
$VNetName          = "vnet-globomantics-prod"
$SubnetName        = "snet-web"
$VMName            = "vm-globomantics-web"
$Size              = "Standard_D2ds_v5"
$NsgName           = "nsg-globomantics-web"
$NicName           = "nic-globomantics-web"
$AdminUsername     = "globomanticsadmin"
$SshPublicKeyPath  = "$HOME/.ssh/id_rsa.pub"   # generate one first if it doesn't exist

$vnet   = Get-AzVirtualNetwork -ResourceGroupName $ResourceGroupName -Name $VNetName
$subnet = Get-AzVirtualNetworkSubnetConfig -VirtualNetwork $vnet -Name $SubnetName

# An empty NSG, bound now — no rules until a later module.
$nsg = New-AzNetworkSecurityGroup -ResourceGroupName $ResourceGroupName -Location $Location -Name $NsgName

# Private-only: no public IP is created or attached to this NIC. (The ASG this
# NIC later joins is created in Module 3, where the rules that target it live.)
$nic = New-AzNetworkInterface -ResourceGroupName $ResourceGroupName -Location $Location -Name $NicName `
  -SubnetId $subnet.Id -NetworkSecurityGroupId $nsg.Id

$sshPublicKey = Get-Content -Path $SshPublicKeyPath -Raw
$placeholderCred = New-Object System.Management.Automation.PSCredential(
  $AdminUsername, (New-Object System.Security.SecureString))

$vmConfig = New-AzVMConfig -VMName $VMName -VMSize $Size -Zone "1" -IdentityType SystemAssigned
$vmConfig = Set-AzVMOperatingSystem -VM $vmConfig -Linux -ComputerName $VMName `
  -Credential $placeholderCred -DisablePasswordAuthentication
$vmConfig = Add-AzVMSshPublicKey -VM $vmConfig -KeyData $sshPublicKey -Path "/home/$AdminUsername/.ssh/authorized_keys"
$vmConfig = Set-AzVMSourceImage -VM $vmConfig -PublisherName Canonical -Offer ubuntu-24_04-lts -Skus server -Version latest
$vmConfig = Add-AzVMNetworkInterface -VM $vmConfig -Id $nic.Id
$vmConfig = Set-AzVMSecurityProfile -VM $vmConfig -SecurityType TrustedLaunch
$vmConfig = Set-AzVMUefi -VM $vmConfig -EnableVtpm $true -EnableSecureBoot $true

New-AzVM -ResourceGroupName $ResourceGroupName -Location $Location -VM $vmConfig | Out-Null

# Data disk: Premium SSD v2, created in the VM's zone, then attached at
# LUN 0 (the numbered slot the guest OS sees the disk attached at).
$diskName = "disk-globomantics-data-01"
$diskConfig = New-AzDiskConfig -Location $Location -Zone "1" -DiskSizeGB 128 -SkuName PremiumV2_LRS `
  -CreateOption Empty -DiskIOPSReadWrite 5000 -DiskMBpsReadWrite 200
New-AzDisk -ResourceGroupName $ResourceGroupName -DiskName $diskName -Disk $diskConfig | Out-Null
$disk = Get-AzDisk -ResourceGroupName $ResourceGroupName -DiskName $diskName

# Friction point, on purpose: Premium SSD v2 has no host caching, so this fails.
try {
  $vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName
  $vm = Add-AzVMDataDisk -VM $vm -Name $diskName -CreateOption Attach -ManagedDiskId $disk.Id -Lun 0 -Caching ReadWrite
  Update-AzVM -ResourceGroupName $ResourceGroupName -VM $vm -ErrorAction Stop | Out-Null
}
catch {
  Write-Host "Expected failure: Premium SSD v2 does not support host caching."
}

# Corrected — re-fetch the VM first so the failed attach isn't carried over.
$vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName
$vm = Add-AzVMDataDisk -VM $vm -Name $diskName -CreateOption Attach -ManagedDiskId $disk.Id -Lun 0 -Caching None
Update-AzVM -ResourceGroupName $ResourceGroupName -VM $vm | Out-Null

# Quick "did it land" check — name, power state, provisioning state.
# (Full intent verification is step 4, 04-verify-configuration.ps1.)
Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -Status |
  Select-Object -Property Name,
    @{ n = "Power"; e = { ($_.Statuses | Where-Object Code -like "PowerState/*").DisplayStatus } },
    @{ n = "Provisioning"; e = { ($_.Statuses | Where-Object Code -like "ProvisioningState/*").DisplayStatus } } |
  Format-Table -AutoSize
