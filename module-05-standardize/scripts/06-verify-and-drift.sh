#!/usr/bin/env bash
# Module 5 — control-plane projection, in-guest evidence,
# identity/network checks, and a drift check against the shared .bicepparam
# file used since 04-version-images.
# Run from the module-05-standardize/ folder so vm-globomantics.bicep resolves.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
VM="vm-globomantics-web-04"
STORAGE_ACCOUNT="stglobomanticslob"
KEY_VAULT="kv-globomantics-lob"
JUMP_VM="vm-globomantics-jump"

# Control-plane projection vs. Module 1's verification checklist.
az vm show -g "$RESOURCE_GROUP" -n "$VM" \
  --query "{size:hardwareProfile.vmSize, sec:securityProfile.securityType, \
            img:storageProfile.imageReference.id, identity:identity.type, \
            tags:tags, dataDisks:storageProfile.dataDisks[].{lun:lun,sku:managedDisk.storageAccountType,caching:caching}}" -o json

# In-guest evidence the control plane can't see. mokutil must be pre-installed
# in the source image; it isn't there by default.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$VM" --command-id RunShellScript \
  --scripts "
    systemctl is-active nginx
    systemctl is-active globomantics-api
    mokutil --sb-state 2>/dev/null
    curl -fsS http://localhost/health
    curl -fsS http://localhost/api/message
    curl -fsS http://localhost/version
    mountpoint /datadrive
    cat /datadrive/marker.txt
  "

# Identity + RBAC check — THIS VM's own role assignments across BOTH of
# Module 3's grants, not ones inherited from an earlier successor's identity.
principalId=$(az vm show -g "$RESOURCE_GROUP" -n "$VM" --query identity.principalId -o tsv)
storageId=$(az storage account show -g "$RESOURCE_GROUP" -n "$STORAGE_ACCOUNT" --query id -o tsv)
kvId=$(az keyvault show -g "$RESOURCE_GROUP" -n "$KEY_VAULT" --query id -o tsv)
az role assignment list --assignee-object-id "$principalId" --scope "$storageId" \
  --query "[].roleDefinitionName" -o tsv
az role assignment list --assignee-object-id "$principalId" --scope "$kvId" \
  --query "[].roleDefinitionName" -o tsv

# Prove the grant actually works end to end — same identity, same command as
# Module 3, run again from this brand-new successor.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$VM" --command-id RunShellScript \
  --scripts "
    az login --identity -o none
    az keyvault secret show --vault-name kv-globomantics-lob --name lob-api-key \
      --query '{name:name, enabled:attributes.enabled}' -o json
  "

# Network path check — from the private admin jump box Module 3 set up.
az network watcher test-connectivity -g "$RESOURCE_GROUP" \
  --source-resource "$JUMP_VM" --dest-resource "$VM" --dest-port 80

# Drift check against the SAME tagged template checkout used since 04-version-images —
# run BEFORE and AFTER a manual, HARMLESS portal change: editing the
# template-managed baselineVersion tag. (Disabling the system-assigned
# identity instead would delete its backing principal and orphan the two role
# assignments above — a real cleanup problem, not a clean teaching moment.)
templatePath=/tmp/vm-globomantics-1.1.0.bicep
az deployment group what-if -g "$RESOURCE_GROUP" --template-file "$templatePath" \
  --parameters vm-globomantics-prod.bicepparam
# ... manually change the baselineVersion tag to '9.9.9' in the portal, then:
az deployment group what-if -g "$RESOURCE_GROUP" --template-file "$templatePath" \
  --parameters vm-globomantics-prod.bicepparam
