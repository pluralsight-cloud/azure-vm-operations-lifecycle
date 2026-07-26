#!/usr/bin/env bash
# Module 5 — snapshot the data disk, restore to a new disk,
# attach DECLARATIVELY through the shared .bicepparam file, then verify the
# guest can actually use it.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
SOURCE_DISK="disk-globomantics-data-01"
SNAPSHOT="snap-globomantics-data-$(date +%Y%m%d)"
RESTORED_DISK="disk-globomantics-data-restored"
TARGET_VM="vm-globomantics-web-04"
GALLERY="gal_globomantics"
IMAGE_DEF="img-globomantics-web"

# Incremental snapshot of the current data disk.
az snapshot create -g "$RESOURCE_GROUP" -n "$SNAPSHOT" \
  --source "$(az disk show -g "$RESOURCE_GROUP" -n "$SOURCE_DISK" --query id -o tsv)" \
  --incremental true

# PSSDv2 snapshots run a background copy; a disk CANNOT be created from the
# snapshot until completionPercent reaches 100. Poll before restoring.
until [ "$(az snapshot show -g "$RESOURCE_GROUP" -n "$SNAPSHOT" \
            --query completionPercent -o tsv | cut -d. -f1)" -ge 100 ]; do
  echo "Waiting for PSSDv2 snapshot background copy to finish..."
  sleep 15
done

# New managed disk from the snapshot, in the successor's zone.
az disk create -g "$RESOURCE_GROUP" -n "$RESTORED_DISK" \
  --source "$SNAPSHOT" --sku PremiumV2_LRS --zone 1

# The NEW disk starts its OWN background copy — separate from the snapshot's.
# It's attachable before this finishes, but can run at reduced performance
# until it does. Poll it too.
until [ "$(az disk show -g "$RESOURCE_GROUP" -n "$RESTORED_DISK" \
            --query completionPercent -o tsv | cut -d. -f1)" -ge 100 ]; do
  echo "Waiting for restored disk's own background copy to finish..."
  sleep 15
done

# Attach DECLARATIVELY, through the SAME desired-state file 04-version-images deployed —
# not a manual `az vm disk attach` the template would then know nothing about.
restoredId=$(az disk show -g "$RESOURCE_GROUP" -n "$RESTORED_DISK" --query id -o tsv)
img110=$(az sig image-version show -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version 1.1.0 --query id -o tsv)
sshKey=$(cat ~/.ssh/id_rsa.pub)
cat > vm-globomantics-prod.bicepparam <<EOF
using none
param location = 'westus2'
param vmSize = 'Standard_D2ds_v5'
param zone = '1'
param dataStorageAccountName = 'stglobomanticslob'
param dataKeyVaultName = 'kv-globomantics-lob'
param vmName = '$TARGET_VM'
param imageVersionId = '$img110'
param adminPublicKey = '$sshKey'
param dataDiskMode = 'existing'
param existingDataDiskId = '$restoredId'
param baselineVersion = '1.1.0'
EOF
# Same tagged checkout 04-version-images committed to — keeps this deploy on the exact
# same desired state, not whatever is on disk in this working copy.
templatePath=/tmp/vm-globomantics-1.1.0.bicep
az deployment group create -g "$RESOURCE_GROUP" --template-file "$templatePath" \
  --parameters vm-globomantics-prod.bicepparam

# Attaching only makes the block device visible to the guest — mount it and
# prove the recovered data is actually there before calling this done.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$TARGET_VM" --command-id RunShellScript \
  --scripts "
    lsblk -f
    sudo mount -a
    mountpoint /datadrive
    cat /datadrive/marker.txt
  "
