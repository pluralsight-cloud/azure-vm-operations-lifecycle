#!/usr/bin/env bash
# Module 1, step 2 — create the VM with identity, network controls, and
# storage. This is a BARE create: no bootstrap, no tags — the VM boots but does
# nothing yet. Bootstrapping (nginx) and tags are step 3.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
LOCATION="westus2"
VM_NAME="vm-globomantics-web"
SIZE="Standard_D2ds_v5"

# One az vm create: zone, identity, and network posture — nothing else.
# (The Application Security Group this VM's NIC later joins is created in
# Module 3, where the rules that target it live — a plain VM doesn't need one.)
# --nsg-rule NONE keeps the new NSG genuinely empty — az vm create's default
# NSG rule would otherwise open inbound SSH to the internet.
# SSH auth uses --generate-ssh-keys (creates a key pair if you don't have one).
# To upload an existing key instead, replace that flag with:
#   --ssh-key-values ~/.ssh/id_rsa.pub
# --security-type TrustedLaunch (+ Secure Boot and vTPM) is set explicitly:
# don't rely on it being the CLI default, or you can land a plain Standard VM.
az vm create -g "$RESOURCE_GROUP" -n "$VM_NAME" \
  --image Ubuntu2404 --size "$SIZE" --zone 1 \
  --vnet-name vnet-globomantics-prod --subnet snet-web \
  --nsg nsg-globomantics-web --nsg-rule NONE --public-ip-address "" \
  --assign-identity '[system]' \
  --security-type TrustedLaunch --enable-secure-boot true --enable-vtpm true \
  --admin-username globomanticsadmin --generate-ssh-keys

# Data disk: Premium SSD v2, created in the VM's zone, then attached at
# LUN 0 (the numbered slot the guest OS sees the disk attached at).
az disk create -g "$RESOURCE_GROUP" -n disk-globomantics-data-01 \
  --size-gb 128 --sku PremiumV2_LRS --zone 1 \
  --disk-iops-read-write 5000 --disk-mbps-read-write 200

# Friction point, on purpose: Premium SSD v2 has no host caching, so this fails.
az vm disk attach -g "$RESOURCE_GROUP" --vm-name "$VM_NAME" \
  --name disk-globomantics-data-01 --caching ReadWrite --lun 0 || true

# Let the failed attempt finish updating before retrying.
az vm wait --updated -g "$RESOURCE_GROUP" -n "$VM_NAME"

# Corrected:
az vm disk attach -g "$RESOURCE_GROUP" --vm-name "$VM_NAME" \
  --name disk-globomantics-data-01 --caching None --lun 0

# Quick "did it land" check — plain table, no --query.
# (Full intent verification is step 4, 04-verify-configuration.sh.)
az vm show -d -g "$RESOURCE_GROUP" -n "$VM_NAME" -o table
