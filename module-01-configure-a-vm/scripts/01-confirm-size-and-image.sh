#!/usr/bin/env bash
# Module 1, step 1 — confirm the size and image before creating anything.
set -euo pipefail

LOCATION="westus2"
SIZE="Standard_D2ds_v5"

# Confirm the size exists in this region, with vCPU/RAM.
# (`az vm list-sizes` is deprecated — `az vm list-skus` is the current command.)
az vm list-skus --location "$LOCATION" --size "$SIZE" \
  --query "[0].{Name:name, vCPUs:capabilities[?name=='vCPUs'].value | [0], RAM_GB:capabilities[?name=='MemoryGB'].value | [0]}" \
  -o table

# Confirm the Ubuntu 24.04 LTS image is Gen2 (Trusted-Launch-capable).
az vm image show --urn Canonical:ubuntu-24_04-lts:server:latest \
  --query "hyperVGeneration" -o tsv
