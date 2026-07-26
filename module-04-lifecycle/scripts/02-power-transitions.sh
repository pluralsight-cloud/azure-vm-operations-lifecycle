#!/usr/bin/env bash
# Module 4 — power transitions and the billing trap.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
SCRATCH="vm-globomantics-scratch"

# 'az vm stop' powers off but leaves the VM ALLOCATED -> compute keeps billing.
# The CLI prints its own warning: the VM will continue to be billed;
# run 'az vm deallocate' to avoid charges.
az vm stop -g "$RG" -n "$VM"

# Deallocate is the cost-saving action: host lease released, compute billing stops.
az vm deallocate -g "$RG" -n "$VM"

az vm get-instance-view -g "$RG" -n "$VM" \
  --query "instanceView.statuses[?starts_with(code,'PowerState')].code" -o tsv
# Expect: PowerState/deallocated

az vm start   -g "$RG" -n "$VM"
az vm restart -g "$RG" -n "$VM"

# Delete on the DISPOSABLE scratch VM only — never vm-globomantics-web.
# --yes skips the confirmation prompt.
az vm delete -g "$RG" -n "$SCRATCH" --yes
