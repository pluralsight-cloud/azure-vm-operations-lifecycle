#Requires -Modules Az.Compute, Az.RecoveryServices
<#
  Module 4 — Az parity for 05-recover-from-backup.sh.
  Enables protection (vault + ENHANCED policy if needed), takes an on-demand
  recovery point, then restores from one.

  NOTE: this VM has a Premium SSD v2 data disk. Azure Backup's Standard policy
  refuses Premium SSD v2 / Ultra disks, so an ENHANCED policy is required
  (also supports Trusted Launch VMs). In Az this is -PolicySubType Enhanced.

#>
$ErrorActionPreference = 'Stop'
$rg='rg-globomantics-prod'; $vm='vm-globomantics-web'
$vaultName='rsv-globomantics'; $stg='stglobomanticsrestore'
$policyName='globomantics-enhanced-daily'

# --- Enable backup (idempotent) -------------------------------------------
$vault = Get-AzRecoveryServicesVault -ResourceGroupName $rg -Name $vaultName -ErrorAction SilentlyContinue
if (-not $vault) {
  $vault = New-AzRecoveryServicesVault -ResourceGroupName $rg -Name $vaultName -Location westus2
}

# Create the ENHANCED (V2) policy if missing — Standard won't protect Premium SSD v2.
$policy = Get-AzRecoveryServicesBackupProtectionPolicy -Name $policyName -VaultId $vault.ID -ErrorAction SilentlyContinue
if (-not $policy) {
  $sch = Get-AzRecoveryServicesBackupSchedulePolicyObject -WorkloadType AzureVM `
           -PolicySubType Enhanced -ScheduleRunFrequency Daily
  $ret = Get-AzRecoveryServicesBackupRetentionPolicyObject -WorkloadType AzureVM `
           -ScheduleRunFrequency Daily
  $policy = New-AzRecoveryServicesBackupProtectionPolicy -Name $policyName -WorkloadType AzureVM `
              -SchedulePolicy $sch -RetentionPolicy $ret -VaultId $vault.ID
}

# Enable protection on the VM against the enhanced policy (no-op if already on).
Enable-AzRecoveryServicesBackupProtection -ResourceGroupName $rg -Name $vm `
  -Policy $policy -VaultId $vault.ID

Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $vm -CommandId RunShellScript `
  -ScriptString 'sudo rm -f /datadrive/marker.txt'

$container = Get-AzRecoveryServicesBackupContainer -ContainerType AzureVM -FriendlyName $vm -VaultId $vault.ID
$item      = Get-AzRecoveryServicesBackupItem -Container $container -WorkloadType AzureVM -VaultId $vault.ID

# On-demand backup with a FUTURE expiry (UTC).
Backup-AzRecoveryServicesBackupItem -Item $item -VaultId $vault.ID `
  -ExpiryDateTimeUTC (Get-Date).ToUniversalTime().AddDays(30)

$rp = Get-AzRecoveryServicesBackupRecoveryPoint -Item $item -VaultId $vault.ID `
        -StartDate (Get-Date).ToUniversalTime().AddDays(-7) -EndDate (Get-Date).ToUniversalTime() |
      Select-Object -First 1

$job = Restore-AzRecoveryServicesBackupItem -RecoveryPoint $rp -VaultId $vault.ID `
        -StorageAccountName $stg -StorageAccountResourceGroupName $rg -TargetResourceGroupName $rg
Wait-AzRecoveryServicesBackupJob -Job $job -VaultId $vault.ID
(Get-AzRecoveryServicesBackupJob -JobId $job.JobId -VaultId $vault.ID).Status   # Expect: Completed

# Attach the restored DATA disk to recover /datadrive (names are system-generated).
$restored = Get-AzDisk -ResourceGroupName $rg |
  Where-Object Name -like 'vm-globomantics-web*' | Sort-Object TimeCreated | Select-Object -Last 1
$v = Get-AzVM -ResourceGroupName $rg -Name $vm
Add-AzVMDataDisk -VM $v -Name $restored.Name -ManagedDiskId $restored.Id -Lun 1 -CreateOption Attach
Update-AzVM -ResourceGroupName $rg -VM $v
