#!/usr/bin/env bash
# Module 3 — paired positive/negative proofs, on BOTH the
# network plane and the identity plane.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
VM="vm-globomantics-web"
nic=$(az vm show -g "$RESOURCE_GROUP" -n "$VM" \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)

# POSITIVE: the client peer -> port 80 should be Allowed, and named.
# Remote port "*" is required (not "0") for Inbound test-ip-flow checks.
az network watcher test-ip-flow -g "$RESOURCE_GROUP" --vm "$VM" --nic "${nic##*/}" \
  --direction Inbound --protocol TCP --local 10.100.1.4:80 --remote "10.100.1.10:*"

# NEGATIVE: the internet -> port 22 should be Denied, and named.
az network watcher test-ip-flow -g "$RESOURCE_GROUP" --vm "$VM" --nic "${nic##*/}" \
  --direction Inbound --protocol TCP --local 10.100.1.4:22 --remote "203.0.113.10:*"

# End-to-end proof from the jump peer (needs the Network Watcher agent on it).
az network watcher test-connectivity -g "$RESOURCE_GROUP" \
  --source-resource vm-globomantics-jump --dest-resource "$VM" --dest-port 80

# --- Network plane proven. Now the identity plane, from inside the VM over
# Bastion, using the managed identity's own permissions — no operator creds.
az login --identity

# POSITIVE: the workload identity's granted read should succeed.
az storage blob list --account-name stglobomanticslob --container-name lob-data \
  --auth-mode login -o table

# NEGATIVE: the workload identity was never granted write — this must fail.
# The `|| true` is deliberate: this command is EXPECTED to return non-zero,
# and `set -e` would otherwise abort the script right here.
printf 'this upload should fail\n' > /tmp/should-fail.txt
az storage blob upload --account-name stglobomanticslob --container-name lob-data \
  --name should-fail.txt --file /tmp/should-fail.txt --auth-mode login || true
