#!/usr/bin/env bash
# Module 5 — deploy a successor as code, Trusted Launch explicit.
# Run from the module-05-standardize/ folder so vm-globomantics.bicep resolves.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
GALLERY="gal_globomantics"
IMAGE_DEF="img-globomantics-web"

imgId=$(az sig image-version show -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version 1.0.0 --query id -o tsv)

# Compile, dry-run, then deploy web-03 pinned to 1.0.0.
az bicep build --file vm-globomantics.bicep

az deployment group what-if -g "$RESOURCE_GROUP" --template-file vm-globomantics.bicep \
  --parameters vmName=vm-globomantics-web-03 imageVersionId="$imgId" \
               adminPublicKey="$(cat ~/.ssh/id_rsa.pub)"

az deployment group create  -g "$RESOURCE_GROUP" --template-file vm-globomantics.bicep \
  --parameters vmName=vm-globomantics-web-03 imageVersionId="$imgId" \
               adminPublicKey="$(cat ~/.ssh/id_rsa.pub)"

# Prove Trusted Launch came through the code path.
az vm show -g "$RESOURCE_GROUP" -n vm-globomantics-web-03 \
  --query securityProfile.securityType -o tsv
