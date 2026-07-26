#!/usr/bin/env bash
# Module 3, step 1 (optional) — put the LOB storage account and Key Vault behind
# PRIVATE ENDPOINTS in the web VNet.
#
# Use this when your tenant policy forbids public network access to storage /
# Key Vault (public access Disabled, account keys disabled). The workload identity
# reads run INSIDE the VM (this same VNet), so once these private endpoints +
# Private DNS zones exist, those reads resolve to the private IPs and succeed
# with zero public exposure. Your workstation still cannot reach the data plane
# directly — that is expected and correct under the policy.
#
# Run after 00-prereqs has created the accounts. Safe to re-run.
set -euo pipefail

RG=rg-globomantics-prod
VNET=vnet-globomantics-prod
SUBNET=snet-web

# --- one-time: allow private endpoints in the subnet + create Private DNS zones.
# The blob zone is SHARED by every storage-account blob endpoint; the vault zone
# is shared by every Key Vault endpoint. Create each zone once. ---
az network vnet subnet update -g "$RG" --vnet-name "$VNET" -n "$SUBNET" \
  --disable-private-endpoint-network-policies true

az network private-dns zone create -g "$RG" -n privatelink.blob.core.windows.net
az network private-dns link vnet create -g "$RG" -z privatelink.blob.core.windows.net \
  -n link-blob --virtual-network "$VNET" --registration-enabled false

az network private-dns zone create -g "$RG" -n privatelink.vaultcore.azure.net
az network private-dns link vnet create -g "$RG" -z privatelink.vaultcore.azure.net \
  -n link-vault --virtual-network "$VNET" --registration-enabled false

# --- helper: create a private endpoint + DNS zone-group for one resource ---
# args: <endpoint-name> <resource-id> <group-id: blob|vault> <dns-zone> <zone-name>
create_pe() {
  local name="$1" resId="$2" groupId="$3" dnsZone="$4" zoneName="$5"
  az network private-endpoint create -g "$RG" -n "$name" \
    --vnet-name "$VNET" --subnet "$SUBNET" \
    --private-connection-resource-id "$resId" \
    --group-id "$groupId" \
    --connection-name "${name}-conn"
  az network private-endpoint dns-zone-group create -g "$RG" \
    --endpoint-name "$name" \
    -n "zg-${zoneName}" \
    --private-dns-zone "$dnsZone" \
    --zone-name "$zoneName"
}

# --- LOB storage account (blob) ---
SA_ID=$(az storage account show -g "$RG" -n stglobomanticslob --query id -o tsv)
create_pe pe-stglobomanticslob-blob "$SA_ID" blob privatelink.blob.core.windows.net blob

# --- Key Vault (vault) ---
KV_ID=$(az keyvault show -g "$RG" -n kv-globomantics-lob --query id -o tsv)
create_pe pe-kv-globomantics-lob "$KV_ID" vault privatelink.vaultcore.azure.net vault

# --- OPTIONAL: flow-log storage account (blob), only if the flow logs (02-restrict-network) must
# also deliver to a private-only account. Shares the same blob DNS zone. ---
# SAF_ID=$(az storage account show -g "$RG" -n stglobomanticsflow --query id -o tsv)
# create_pe pe-stglobomanticsflow-blob "$SAF_ID" blob privatelink.blob.core.windows.net blob

echo "Private endpoints ready. In-VNet callers (the VM) now resolve these"
echo "resources to their private IPs; run the workload-identity reads from inside the VM."
