#!/usr/bin/env bash
# Module 3 — least-privilege workload identity.
# Requires 00-prereqs.sh: stglobomanticslob + lob-data, and an RBAC-enabled
# kv-globomantics-lob + lob-api-key. The Key Vault MUST use the RBAC model or
# the "Key Vault Secrets User" grant is inert.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"

# These already exist (staged by 00-prereqs) — list them so it's clear this step
# grants access to pre-existing resources rather than creating storage/secrets.
az storage account list -g "$RESOURCE_GROUP" --query "[].name" -o tsv
az keyvault list -g "$RESOURCE_GROUP" --query "[].name" -o tsv

# Confirm the target VM has a system-assigned identity to grant to (returns the
# identity block with a principalId). Module 1 enabled this for the web VM.
az vm identity show -g "$RESOURCE_GROUP" -n vm-globomantics-web -o json

# Not every VM starts with one. vm-globomantics-jump has it OFF — show how to
# check, then enable a system-assigned identity when it's missing. Enabling
# grants nothing on its own; the role assignment below is the separate step.
az vm identity show -g "$RESOURCE_GROUP" -n vm-globomantics-jump -o json
az vm identity assign -g "$RESOURCE_GROUP" -n vm-globomantics-jump

pid=$(az vm identity show -g "$RESOURCE_GROUP" -n vm-globomantics-web --query principalId -o tsv)
saId=$(az storage account show -g "$RESOURCE_GROUP" -n stglobomanticslob --query id -o tsv)

# Least privilege: a DATA-plane role, scoped to ONE storage account only.
az role assignment create --assignee-object-id "$pid" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Reader" --scope "$saId"

# For a genuine secret: Key Vault Secrets User on a single vault, no keys in code.
kvId=$(az keyvault show -g "$RESOURCE_GROUP" -n kv-globomantics-lob --query id -o tsv)
az role assignment create --assignee-object-id "$pid" --assignee-principal-type ServicePrincipal \
  --role "Key Vault Secrets User" --scope "$kvId"

# The three commands below run INSIDE the VM (over Bastion), not on your machine
# — that's the only place the identity's IMDS token endpoint is reachable. A
# stock Ubuntu image has no Azure CLI, so install it first if it isn't present:
#   curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
# (Windows VMs: use the MSI installer instead.)
#
# From inside the VM (via Bastion): sign in AS the managed identity, then prove
# both grants. RBAC propagation isn't immediate — commonly several minutes,
# up to about ten — expect a 403 then success once it takes effect.
az login --identity
az storage blob list --account-name stglobomanticslob --container-name lob-data --auth-mode login -o table

# Prove the secret is reachable WITHOUT ever printing its value.
az keyvault secret show --vault-name kv-globomantics-lob --name lob-api-key \
  --query "{name:name, enabled:attributes.enabled}" -o json

# Prove the boundary the other way: this control-plane read is EXPECTED to FAIL
# with AuthorizationFailed. The identity has a DATA-plane role (Storage Blob Data
# Reader), so it can read blobs but not the account object itself (control
# plane) — least privilege, proven with a real denial.
# NOTE: a separate 'ForbiddenByConnection / public network access is disabled'
# on Key Vault is a NETWORK block, not RBAC — fix with a private endpoint or an
# approved network, not another role.
az storage account show -n stglobomanticslob -g rg-globomantics-prod \
  --query "networkRuleSet.defaultAction" -o tsv

# ---------------------------------------------------------------------------
# Quick contrast: a USER-ASSIGNED identity with a WRITE role. Everything above
# used the VM's system-assigned identity with read-only roles; this adds a
# reusable, standalone identity that can CREATE keys.
az identity create -g "$RESOURCE_GROUP" -n id-globomantics-lob
az vm identity assign -g "$RESOURCE_GROUP" -n vm-globomantics-web \
  --identities id-globomantics-lob

uaPid=$(az identity show -g "$RESOURCE_GROUP" -n id-globomantics-lob --query principalId -o tsv)
# Key Vault Crypto Officer allows create + list keys (write), not just read.
az role assignment create --assignee-object-id "$uaPid" --assignee-principal-type ServicePrincipal \
  --role "Key Vault Crypto Officer" --scope "$kvId"

# Client ID selects this identity when the VM carries more than one.
uaClientId=$(az identity show -g "$RESOURCE_GROUP" -n id-globomantics-lob --query clientId -o tsv)

# From inside the VM (via Bastion): sign in AS the user-assigned identity, then
# create a key and list it back — writes the read-only identity couldn't do.
az login --identity --username "$uaClientId"
az keyvault key create --vault-name kv-globomantics-lob --name lob-signing-key --kty RSA
az keyvault key list --vault-name kv-globomantics-lob -o table
