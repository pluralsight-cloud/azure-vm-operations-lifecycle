#!/usr/bin/env bash
# Module 4 — volatile (temp disk) vs. persistent (data disk).
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"

# Marker on the TEMP disk (/mnt) — the local disk the 'd' in D2ds_v5 gave us.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "echo proof-\$(date +%s) | sudo tee /mnt/marker.txt; cat /mnt/marker.txt"

# Same marker on the DATA disk (/datadrive) for contrast.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "echo proof-\$(date +%s) | sudo tee /datadrive/marker.txt; cat /datadrive/marker.txt"

az vm deallocate -g "$RG" -n "$VM"
az vm start      -g "$RG" -n "$VM"

# Temp-disk marker is gone (expected); data-disk marker survives.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "ls -l /mnt/marker.txt 2>&1 || echo 'TEMP DISK WIPED (expected)'; cat /datadrive/marker.txt"
