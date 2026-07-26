#!/usr/bin/env bash
# Module 4 — back up and restore the VM with Azure Backup.
# Enables protection (creating the vault + an ENHANCED policy if needed),
# takes an on-demand recovery point, then restores from one.
#
# NOTE: this VM has a Premium SSD v2 data disk. Azure Backup's built-in Standard
# policy REFUSES Premium SSD v2 / Ultra disks
# (UltraAndPremiumSSDv2DiskNotSupportedWithStandardPolicy), so we must use an
# ENHANCED (V2) policy. Enhanced also supports Trusted Launch VMs.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
VAULT="rsv-globomantics"
STG="stglobomanticsrestore"
POLICY="globomantics-enhanced-daily"

# retain-until format is dd-mm-yyyy (UTC) and must be in the future — compute
# it at run time rather than hardcoding a date that will eventually expire.
RETAIN_UNTIL=$(date -u -d "+30 days" +%d-%m-%Y)      # macOS: date -u -v+30d +%d-%m-%Y

# --- Enable backup (idempotent) -------------------------------------------
# Create the vault if it doesn't exist.
az backup vault show -g "$RG" -n "$VAULT" >/dev/null 2>&1 || \
  az backup vault create -g "$RG" -n "$VAULT" -l westus2

# Create the ENHANCED (V2) policy if it doesn't exist. Standard won't protect
# a Premium SSD v2 data disk; an enhanced policy will.
if ! az backup policy show -g "$RG" --vault-name "$VAULT" -n "$POLICY" >/dev/null 2>&1; then
  cat > /tmp/enhanced-policy.json <<'JSON'
{
  "properties": {
    "backupManagementType": "AzureIaasVM",
    "policyType": "V2",
    "instantRpRetentionRangeInDays": 2,
    "schedulePolicy": {
      "schedulePolicyType": "SimpleSchedulePolicyV2",
      "scheduleRunFrequency": "Daily",
      "dailySchedule": { "scheduleRunTimes": ["2026-01-01T02:00:00Z"] }
    },
    "retentionPolicy": {
      "retentionPolicyType": "LongTermRetentionPolicy",
      "dailySchedule": {
        "retentionTimes": ["2026-01-01T02:00:00Z"],
        "retentionDuration": { "count": 30, "durationType": "Days" }
      }
    },
    "timeZone": "UTC"
  }
}
JSON
  az backup policy create -g "$RG" --vault-name "$VAULT" --name "$POLICY" \
    --backup-management-type AzureIaasVM --workload-type VM \
    --policy @/tmp/enhanced-policy.json
fi

# Enable protection on the VM against the enhanced policy (no-op if already on).
az backup protection enable-for-vm -g "$RG" --vault-name "$VAULT" \
  --vm "$VM" --policy-name "$POLICY"

# Simulate loss, on purpose — the marker lives on the DATA disk.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "sudo rm -f /datadrive/marker.txt"

# On-demand backup. Friendly container/item names REQUIRE --backup-management-type.
az backup protection backup-now -g "$RG" --vault-name "$VAULT" \
  --container-name "$VM" --item-name "$VM" \
  --backup-management-type AzureIaasVM --retain-until "$RETAIN_UNTIL"

# Latest recovery point — friendly names again require --backup-management-type.
rp=$(az backup recoverypoint list -g "$RG" --vault-name "$VAULT" \
  --container-name "$VM" --item-name "$VM" \
  --backup-management-type AzureIaasVM --query "[0].name" -o tsv)

# Restore disks (async). Restores ALL disks of the VM into the target RG.
jobId=$(az backup restore restore-disks -g "$RG" --vault-name "$VAULT" \
  --container-name "$VM" --item-name "$VM" --rp-name "$rp" \
  --storage-account "$STG" --target-resource-group "$RG" --query name -o tsv)

az backup job show -g "$RG" --vault-name "$VAULT" --name "$jobId" --query status -o tsv
# Expect (after the cut): Completed

# Restore produced NEW, system-generated managed disks. Attach the restored
# DATA disk to recover /datadrive — an OS-disk swap would not bring it back.
restoredDataDisk=$(az disk list -g "$RG" \
  --query "sort_by([?starts_with(name,'vm-globomantics-web')], &timeCreated)[-1].name" -o tsv)
az vm disk attach -g "$RG" --vm-name "$VM" --name "$restoredDataDisk" --lun 1

# Verify the "lost" data is actually back.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "cat /datadrive/marker.txt"
