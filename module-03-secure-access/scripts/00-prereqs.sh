#!/usr/bin/env bash
# Module 3, step 0 — pre-build the resources the demo assumes already exist.
# Run once, before the rest of this module's scripts. Creates: flow-log
# storage + Log Analytics workspace (step 2), LOB storage + container + blob
# and an RBAC-enabled Key Vault + secret (step 4), and an unauthorized test
# peer VM (step 6). Also creates the client-peer ASG and groups the inherited
# jump box's NIC, and installs the connectivity agent used in step 5.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
LOCATION="westus2"

# Flow logs need the Insights provider registered in the subscription.
az provider register -n Microsoft.Insights
az provider register -n Microsoft.OperationalInsights
az provider register -n Microsoft.KeyVault

# --- Step 2 prerequisites: flow-log storage + Log Analytics workspace ---
az storage account create -g rg-globomantics-prod -n stglobomanticsflow -l westus2 \
  --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
  --public-network-access Enabled

az monitor log-analytics workspace create -g rg-globomantics-prod -n law-globomantics -l westus2

# --- Step 4 prerequisites: LOB storage + container + a sample blob ---
az storage account create -g rg-globomantics-prod -n stglobomanticslob -l westus2 \
  --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
  --public-network-access Enabled

# On subscriptions where shared-key auth is disabled by policy, data-plane ops
# must use Entra auth (--auth-mode login), and even an Owner needs a DATA-plane
# role to write blobs. Grant it to the signed-in user, then let it propagate.
me=$(az ad signed-in-user show --query id -o tsv)
saId=$(az storage account show -g "$RESOURCE_GROUP" -n stglobomanticslob --query id -o tsv)
az role assignment create --assignee-object-id "$me" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$saId"
echo "Waiting for the storage role assignment to propagate..."
sleep 60

az storage container create --account-name stglobomanticslob -n lob-data --auth-mode login
echo "sample lob record" > /tmp/lob-sample.txt
az storage blob upload --account-name stglobomanticslob -c lob-data \
  -n lob-sample.txt -f /tmp/lob-sample.txt --overwrite --auth-mode login

# --- Step 4 prerequisites: Key Vault on the RBAC model, plus a real secret ---
# CRITICAL: --enable-rbac-authorization true is what makes "Key Vault Secrets
# User" actually control data-plane access later. Without it the vault uses
# the legacy access-policy model and the RBAC role grants nothing.
az keyvault create -g rg-globomantics-prod -n kv-globomantics-lob -l westus2 \
  --enable-rbac-authorization true \
  --public-network-access Enabled

kvId=$(az keyvault show -g "$RESOURCE_GROUP" -n kv-globomantics-lob --query id -o tsv)
me=$(az ad signed-in-user show --query id -o tsv)

# On an RBAC vault, even the creator needs a data-plane role to write secrets.
az role assignment create --assignee-object-id "$me" --assignee-principal-type User \
  --role "Key Vault Secrets Officer" --scope "$kvId"
echo "Waiting for the role assignment to propagate (commonly a few minutes, up to about ten)..."
sleep 60
az keyvault secret set --vault-name kv-globomantics-lob --name lob-api-key --value "REDACTED-demo-key"

# --- The jump VM is inherited from Module 2 — verify it exists. Its ASG
#     (asg-globomantics-clients) and NIC membership are created first in
#     step 2 (02-restrict-network), so they are intentionally NOT staged here. ---
az vm show -g "$RESOURCE_GROUP" -n vm-globomantics-jump >/dev/null \
  || { echo "MISSING: vm-globomantics-jump (expected client peer from Module 2)"; exit 1; }

# The reachability check in step 5 needs the Network Watcher agent on the
# SOURCE VM only.
az vm extension set -g "$RESOURCE_GROUP" --vm-name vm-globomantics-jump \
  --name NetworkWatcherAgentLinux --publisher Microsoft.Azure.NetworkWatcher --version 1.4

# --- Step 6 prerequisite: an unauthorized-but-routable test source ---
# Same VNet/subnet as the web VM, so a real route exists — but deliberately
# NOT added to any ASG, so no NSG allow rule covers it. Used in 06-diagnose-failures to
# prove a security-rule denial against a realistic private source, instead
# of an internet source the private-only web VM could never actually see.
az vm create -g "$RESOURCE_GROUP" -n vm-globomantics-partner \
  --image Ubuntu2404 --size Standard_B1s \
  --vnet-name vnet-globomantics-prod --subnet snet-web \
  --nsg "" --public-ip-address "" \
  --admin-username globomanticsadmin --generate-ssh-keys \
  --tags env=prod purpose=diagnostic-test-source

# --- Step 6 prerequisite: the wrong-scope target for the misconfiguration ---
# An otherwise-unused storage account. Step 6's README/pre-staging block moves
# the Blob Data Reader grant here (after step 4 creates it) so there's a real
# authorization failure to diagnose.
az storage account create -g "$RESOURCE_GROUP" -n stglobomantics-wrong -l "$LOCATION" \
  --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2

echo "Prerequisites ready."
