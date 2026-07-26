#!/usr/bin/env bash
# Reference only — NOT part of this course's build (the VM stays
# private-only throughout). Shows why a Standard SKU public IP must be
# created as Static, not Dynamic.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"

# This fails — Standard SKU public IPs only support static allocation.
az network public-ip create -g "$RESOURCE_GROUP" -n pip-example \
  --sku Standard --allocation-method Dynamic || true

# Corrected:
az network public-ip create -g "$RESOURCE_GROUP" -n pip-example \
  --sku Standard --allocation-method Static --zone 1 2 3
