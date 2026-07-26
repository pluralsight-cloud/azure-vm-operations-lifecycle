#!/usr/bin/env bash
# Module 1, step 4 — verify the VM matches intent: two different proofs,
# the control plane's view and an in-guest check it can't see.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
VM_NAME="vm-globomantics-web"

# Control-plane proof, plain view first — everything the control plane knows
# (a lot of JSON; every fact we need is in here).
az vm show -d -g "$RESOURCE_GROUP" -n "$VM_NAME" -o json

# Then focus it with --query — just the fields that prove intent.
az vm show -d -g "$RESOURCE_GROUP" -n "$VM_NAME" \
  --query "{power:powerState, prov:provisioningState, size:hardwareProfile.vmSize, \
            sec:securityProfile.securityType, \
            secureBoot:securityProfile.uefiSettings.secureBootEnabled, \
            vtpm:securityProfile.uefiSettings.vTpmEnabled, \
            identity:identity.type, \
            dataDisks:storageProfile.dataDisks[].{lun:lun, sku:managedDisk.storageAccountType, caching:caching}, \
            privateIp:privateIps, publicIp:publicIps}" \
  -o json

# In-guest proof — control-plane state can't see inside the VM, so this is
# a separate check.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$VM_NAME" \
  --command-id RunShellScript --scripts "systemctl is-active nginx"
