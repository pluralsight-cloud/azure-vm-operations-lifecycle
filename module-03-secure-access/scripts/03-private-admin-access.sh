#!/usr/bin/env bash
# Module 3 — Azure Bastion for keyless, no-public-IP admin.
# az network bastion is part of the auto-installing 'bastion' CLI extension
# (CLI >= 2.62). Bastion provisioning takes ~10 min; pre-build first.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"

# Standard Bastion into the pre-existing AzureBastionSubnet (must be named
# exactly that, minimum /26). --enable-tunneling is REQUIRED for the native
# client 'az network bastion ssh' used below.
az network public-ip create -g "$RESOURCE_GROUP" -n pip-bastion \
  --sku Standard --allocation-method Static
az network bastion create -g "$RESOURCE_GROUP" -n bastion-globomantics --sku Standard \
  --vnet-name vnet-globomantics-prod --public-ip-address pip-bastion --enable-tunneling true

# SSH through Bastion — no public IP on vm-globomantics-web at any point.
# Run from a local workstation (the native client path isn't supported in
# Cloud Shell).
az network bastion ssh -n bastion-globomantics -g "$RESOURCE_GROUP" \
  --target-resource-id "$(az vm show -g "$RESOURCE_GROUP" -n vm-globomantics-web --query id -o tsv)" \
  --auth-type ssh-key --username globomanticsadmin --ssh-key ~/.ssh/id_rsa
