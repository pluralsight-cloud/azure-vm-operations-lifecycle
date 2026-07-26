#!/usr/bin/env bash
# Module 2 — confirm health and reachability with evidence.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
JUMP="vm-globomantics-jump"

# 1) Power + provisioning state in one line.
az vm get-instance-view -g "$RG" -n "$VM" \
  --query "instanceView.statuses[].code" -o tsv
# Expect both:
# ProvisioningState/succeeded
# PowerState/running

# 2) Resource Health — the platform's own verdict on THIS VM.
#    Stable GA api-version 2024-02-01 (2023-07-01-preview is a preview build
#    and is not in the currently supported api-version list).
VM_ID="$(az vm show -g "$RG" -n "$VM" --query id -o tsv)"
az rest --method get \
  --uri "${VM_ID}/providers/Microsoft.ResourceHealth/availabilityStatuses/current?api-version=2024-02-01" \
  --query "properties.availabilityState" -o tsv
# Expect: Available

# 3) Prove the app port is reachable WITHOUT logging in, sourced from the jump
#    peer. test-connectivity needs the Network Watcher agent extension on the
#    SOURCE VM only (vm-globomantics-jump) — the destination does not need it.
az network watcher test-connectivity -g "$RG" \
  --source-resource "$JUMP" --dest-resource "$VM" \
  --protocol Tcp --dest-port 80 \
  --query connectionStatus -o tsv
# Filtered to connectionStatus on purpose. In this module it returns Unreachable:
# DenyWebInbound blocks TCP 80 on nsg-globomantics-web. Name the symptom here;
# diagnose it in step 5.
