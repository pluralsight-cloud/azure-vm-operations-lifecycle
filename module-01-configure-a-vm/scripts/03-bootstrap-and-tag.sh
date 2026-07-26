#!/usr/bin/env bash
# Module 1, step 3 — bootstrap the bare VM, then tag it.
# Step 2 created a VM that boots but does nothing. Here we install nginx on it
# in-guest through the Azure agent (Run Command — no SSH, no inbound path), then
# add identifying tags. Both work on an already-created VM.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
VM_NAME="vm-globomantics-web"

# Bootstrap: install nginx + a health page, in-guest via the agent.
# (The Custom Script Extension is the tracked, re-appliable alternative;
# Run Command is the lighter one-shot used here.)
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$VM_NAME" \
  --command-id RunShellScript \
  --scripts "apt-get update && apt-get install -y nginx curl && echo 'Globomantics LOB API' > /var/www/html/index.html && systemctl enable --now nginx"

# Prove the bootstrap took, from inside the VM.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$VM_NAME" \
  --command-id RunShellScript --scripts "curl -s http://localhost"

# The tracked alternative: the same install delivered as the Custom Script
# Extension. Unlike Run Command, this installs as a first-class extension ON the
# VM — it shows in the VM's state, re-applies on reimage, and re-runs when you
# change its settings. Put secrets (tokens, keyed URLs) in --protected-settings.
# (nginx is already installed above, so this run reports it's already current —
# that idempotency is the point.)
az vm extension set -g "$RESOURCE_GROUP" --vm-name "$VM_NAME" \
  --name CustomScript --publisher Microsoft.Azure.Extensions --version 2.1 \
  --settings '{"commandToExecute":"apt-get update && apt-get install -y nginx && echo \"Globomantics LOB API\" > /var/www/html/index.html && systemctl enable --now nginx"}'

# It's now tracked on the VM (Run Command leaves nothing behind).
az vm extension list -g "$RESOURCE_GROUP" --vm-name "$VM_NAME" \
  --query "[].{name:name, provisioningState:provisioningState}" -o table

# Tags: identifying metadata. Unlike cloud-init, tags aren't create-time-only —
# set them any time.
az vm update -g "$RESOURCE_GROUP" -n "$VM_NAME" \
  --set tags.env=prod tags.app=globomantics-lob tags.owner=lob-team tags.costCenter=CC-1001

az vm show -g "$RESOURCE_GROUP" -n "$VM_NAME" --query tags -o json

# ── From-birth alternative (not run here) ───────────────────────────────────
# On a fresh build you'd bake bootstrap + tags into the create instead, by
# adding these two flags to step 2's `az vm create` (see cloud-init-web.yaml):
#   --custom-data @cloud-init-web.yaml \
#   --tags env=prod app=globomantics-lob owner=lob-team costCenter=CC-1001
# cloud-init only runs on first boot, so it must ride in on the create; you'd
# verify it with:
#   az vm run-command invoke ... --scripts "cloud-init status --wait"
