#!/usr/bin/env bash
# Module 2 — monitor before it fails: AMA, a DCR, a platform
# metric, and a metric alert, then drive load so the alert fires.
# Requires dcr-globomantics-linux and law-globomantics to already exist
# (pre-built first per the module's Running Example).
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
DCR="dcr-globomantics-linux"
DCRA="dcra-globomantics-web"
ALERT="alert-globomantics-cpu"

VM_ID="$(az vm show -g "$RG" -n "$VM" --query id -o tsv)"

# Install the Azure Monitor Agent (AMA).
az vm extension set -g "$RG" --vm-name "$VM" \
  --name AzureMonitorLinuxAgent --publisher Microsoft.Azure.Monitor \
  --enable-auto-upgrade true

# Associate the pre-built Data Collection Rule (perf counters + Syslog).
DCR_ID="$(az monitor data-collection rule show -g "$RG" -n "$DCR" --query id -o tsv)"
az monitor data-collection rule association create \
  --name "$DCRA" --rule-id "$DCR_ID" --resource "$VM_ID"

# Platform metric (no agent needed) — memory % is a GUEST metric, so it won't
# show up here; that's the point of this step, not a mistake.
az monitor metrics list --resource "$VM_ID" \
  --metric "Percentage CPU" --interval PT1M --aggregation Average -o table

# Metric alert on CPU > 80%.
az monitor metrics alert create -n "$ALERT" -g "$RG" \
  --scopes "$VM_ID" \
  --condition "avg Percentage CPU > 80" --window-size 5m --evaluation-frequency 1m

# Drive load on purpose so the alert fires. Run past the alert's 5-minute window
# and match workers to the vCPU count, so the average actually clears 80%
az vm run-command invoke -g "$RG" -n "$VM" \
  --command-id RunShellScript \
  --scripts "export DEBIAN_FRONTEND=noninteractive; command -v stress >/dev/null || sudo apt-get install -y stress; stress --cpu \$(nproc) --timeout 360"
