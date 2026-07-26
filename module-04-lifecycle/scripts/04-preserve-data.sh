#!/usr/bin/env bash
# Module 4 — three ways to preserve data across changes.
# Requires vm-globomantics-web2 to already exist (pre-built per the module's
# Running Example). The known-good OS disk (disk-globomantics-os-goldenknown)
# is auto-created from a snapshot of the current OS disk in step 3 if missing.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
VM2="vm-globomantics-web2"
DATADISK="disk-globomantics-data-01"
GOLDEN="disk-globomantics-os-goldenknown"

# 1) Incremental snapshot of the data disk (deltas only).
dataDiskId=$(az disk show -g "$RG" -n "$DATADISK" --query id -o tsv)
az snapshot create -g "$RG" -n "snap-globomantics-data-$(date +%Y%m%d)" \
  --source "$dataDiskId" --incremental true

# 2) Detach the data disk and attach it to a second VM; files travel with the disk.
az vm disk detach -g "$RG" --vm-name "$VM"  --name "$DATADISK"
az vm disk attach -g "$RG" --vm-name "$VM2" --name "$DATADISK" --lun 0 --caching None

# Reattach to the primary VM before continuing the module.
az vm disk detach -g "$RG" --vm-name "$VM2" --name "$DATADISK"
az vm disk attach -g "$RG" --vm-name "$VM"  --name "$DATADISK" --lun 0 --caching None

# 3) OS-disk swap — fast rollback, NO deallocation required (same-size,
#    compatible disk is the only real requirement).
#
# If the known-good OS disk doesn't exist yet (fresh/rebuilt lab, or the
# prereq wasn't run), build it from a snapshot of the CURRENT OS disk. Sourcing
# it from this VM's own OS disk guarantees the swap requirements are met:
# identical size, Hyper-V generation (Gen2), and Trusted Launch security type,
# all inherited through the snapshot. (In a real rollback the golden disk would
# be an earlier known-good image, not a copy of "now" — here it just gives the
# swap a valid, compatible target to demonstrate the mechanism.)
if ! az disk show -g "$RG" -n "$GOLDEN" >/dev/null 2>&1; then
  echo "Golden OS disk '$GOLDEN' not found — building it from the current OS disk..."
  curOsDiskId=$(az vm show -g "$RG" -n "$VM" \
    --query "storageProfile.osDisk.managedDisk.id" -o tsv)
  # A zonal VM's OS disk must live in the SAME availability zone as the VM, or
  # the attach fails with "not in zone 'N'". Read the VM's zone (empty for a
  # non-zonal VM) and create the disk there.
  vmZone=$(az vm show -g "$RG" -n "$VM" --query "zones[0]" -o tsv)
  az snapshot create -g "$RG" -n "snap-globomantics-os-golden" \
    --source "$curOsDiskId" --incremental true
  snapId=$(az snapshot show -g "$RG" -n "snap-globomantics-os-golden" --query id -o tsv)
  if [ -n "$vmZone" ]; then
    az disk create -g "$RG" -n "$GOLDEN" --source "$snapId" --zone "$vmZone"
  else
    az disk create -g "$RG" -n "$GOLDEN" --source "$snapId"
  fi
fi

# Swap using the replacement disk's RESOURCE ID (not just its name).
goldenId=$(az disk show -g "$RG" -n "$GOLDEN" --query id -o tsv)
az vm update -g "$RG" -n "$VM" --os-disk "$goldenId"
az vm restart -g "$RG" -n "$VM"
