#!/usr/bin/env bash
# Module 3 — least-privilege NSG rules with ASGs + service
# tags, then VNet flow logs (the current path; NSG flow logs are legacy).
# CRITICAL: closes the default AllowVNetInBound gap (priority 65000) with
# explicit VNet-scoped denies, and scopes SSH to the AzureBastionSubnet only.
# Requires 00-prereqs.sh (stglobomanticsflow, law-globomantics).
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
LOCATION="westus2"
NSG="nsg-globomantics-web"

# VNet flow logs (at the end of this script) are emitted through the
# Microsoft.Insights provider, so it must be registered in the subscription
# first. One-time and idempotent — a no-op if it's already registered. Shown
# here (not hidden in prereqs) because a "flow log won't create" error almost
# always traces back to an unregistered provider.
az provider register -n Microsoft.Insights

# Clean up Module 2's teaching artifact and quick fix first.
az network nsg rule delete -g "$RESOURCE_GROUP" --nsg-name "$NSG" -n DenyWebInbound
az network nsg rule delete -g "$RESOURCE_GROUP" --nsg-name "$NSG" -n AllowWebInbound

# The web VM leaves Module 1 as a plain VM (no ASG). The ASG is a security-model
# object, so it's created here, with the rules that target it. Create the group,
# then add the web VM's NIC — a rule whose destination is an ASG matches nothing
# until the NIC is a member.
az network asg create -g "$RESOURCE_GROUP" -n asg-globomantics-web --location "$LOCATION"
nicId=$(az vm show -g "$RESOURCE_GROUP" -n vm-globomantics-web \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)
ipcfg=$(az network nic ip-config list --nic-name "$(basename "$nicId")" \
  -g "$RESOURCE_GROUP" --query "[0].name" -o tsv)
az network nic ip-config update -g "$RESOURCE_GROUP" \
  --nic-name "$(basename "$nicId")" -n "$ipcfg" \
  --application-security-groups asg-globomantics-web

# Same pattern for the client peer — the SOURCE end of the ASG-to-ASG rule.
# An ASG-to-ASG rule needs a real group on BOTH ends, so create the clients ASG
# here too and add the jump VM's NIC to it (dynamic NIC/ip-config lookup — no
# hardcoded nic-globomantics-jump / ipconfig1 assumption).
az network asg create -g "$RESOURCE_GROUP" -n asg-globomantics-clients --location "$LOCATION"
jumpNicId=$(az vm show -g "$RESOURCE_GROUP" -n vm-globomantics-jump \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)
jumpIpcfg=$(az network nic ip-config list --nic-name "$(basename "$jumpNicId")" \
  -g "$RESOURCE_GROUP" --query "[0].name" -o tsv)
az network nic ip-config update -g "$RESOURCE_GROUP" \
  --nic-name "$(basename "$jumpNicId")" -n "$jumpIpcfg" \
  --application-security-groups asg-globomantics-clients

# The deliberate design: ASG-to-ASG, not IP lists.
az network nsg rule create -g "$RESOURCE_GROUP" --nsg-name "$NSG" \
  -n AllowWebFromClients --priority 100 --direction Inbound --access Allow \
  --protocol Tcp --destination-asgs asg-globomantics-web --destination-port-ranges 80 \
  --source-asgs asg-globomantics-clients

# Bastion is the ONLY approved SSH source — scoped to the pre-existing
# AzureBastionSubnet's address range, not a raw VNet allow.
bastionPrefix=$(az network vnet subnet show -g "$RESOURCE_GROUP" \
  --vnet-name vnet-globomantics-prod -n AzureBastionSubnet --query addressPrefix -o tsv)
az network nsg rule create -g "$RESOURCE_GROUP" --nsg-name "$NSG" \
  -n AllowSshFromBastion --priority 110 --direction Inbound --access Allow \
  --protocol Tcp --source-address-prefixes "$bastionPrefix" \
  --destination-asgs asg-globomantics-web --destination-port-ranges 22

# Explicit deny for SSH from the internet (defense in depth — Bastion never
# needs this path open, but we make the intent explicit).
az network nsg rule create -g "$RESOURCE_GROUP" --nsg-name "$NSG" \
  -n DenySshFromInternet --priority 300 --direction Inbound --access Deny \
  --protocol Tcp --source-address-prefixes Internet --destination-port-ranges 22

# CRITICAL: every NSG ships with a default AllowVNetInBound rule at priority
# 65000 that lets any resource in the VNet reach any other. The two allows
# above don't remove that default; they just outrank it. Without the two
# explicit denies below, any other VM in this VNet could still reach 80/22
# through that default rule — these denies close that gap.
az network nsg rule create -g "$RESOURCE_GROUP" --nsg-name "$NSG" \
  -n DenyWebFromOtherVNet --priority 200 --direction Inbound --access Deny \
  --protocol Tcp --source-address-prefixes VirtualNetwork \
  --destination-asgs asg-globomantics-web --destination-port-ranges 80
az network nsg rule create -g "$RESOURCE_GROUP" --nsg-name "$NSG" \
  -n DenySshFromOtherVNet --priority 210 --direction Inbound --access Deny \
  --protocol Tcp --source-address-prefixes VirtualNetwork \
  --destination-asgs asg-globomantics-web --destination-port-ranges 22

# Current flow-logging path (NSG flow logs are legacy). --storage-account and
# --workspace resolve by name within -g and must already exist in this region.
# Supplying --workspace auto-enables Traffic Analytics (no --traffic-analytics
# value to mistype).
az network watcher flow-log create -l "$LOCATION" -n fl-globomantics-vnet \
  --vnet vnet-globomantics-prod -g "$RESOURCE_GROUP" \
  --storage-account stglobomanticsflow --workspace law-globomantics
