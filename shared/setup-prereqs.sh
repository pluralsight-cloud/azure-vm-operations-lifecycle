#!/usr/bin/env bash
# Shared prerequisites for the Azure VM Operations and Lifecycle course.
# Creates the resource group and virtual network every module reuses.
# Run this once, before Module 1. Safe to re-run.
set -euo pipefail

LOCATION="westus2"
RESOURCE_GROUP="rg-globomantics-prod"
VNET_NAME="vnet-globomantics-prod"
VNET_PREFIX="10.100.0.0/16"
WEB_SUBNET_NAME="snet-web"
WEB_SUBNET_PREFIX="10.100.1.0/24"
BASTION_SUBNET_PREFIX="10.100.2.0/26"   # reserved for a later module (Azure Bastion)
NAT_GATEWAY_NAME="nat-globomantics-web"
NAT_PUBLIC_IP_NAME="pip-nat-globomantics-web"

az group create \
  --name "$RESOURCE_GROUP" \
  --location "$LOCATION"

az network vnet create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VNET_NAME" \
  --address-prefix "$VNET_PREFIX" \
  --subnet-name "$WEB_SUBNET_NAME" \
  --subnet-prefix "$WEB_SUBNET_PREFIX"

# AzureBastionSubnet must use this exact name.
az network vnet subnet create \
  --resource-group "$RESOURCE_GROUP" \
  --vnet-name "$VNET_NAME" \
  --name AzureBastionSubnet \
  --address-prefixes "$BASTION_SUBNET_PREFIX"

# The web VM in this course is deliberately private (no public IP). Azure no
# longer guarantees implicit outbound internet access for new VNets, so we
# provision an explicit NAT Gateway on snet-web — this is what lets cloud-init
# reach the internet to install nginx in Module 1's bootstrap demo.
az network public-ip create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$NAT_PUBLIC_IP_NAME" \
  --sku Standard \
  --allocation-method Static

az network nat gateway create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$NAT_GATEWAY_NAME" \
  --public-ip-addresses "$NAT_PUBLIC_IP_NAME"

az network vnet subnet update \
  --resource-group "$RESOURCE_GROUP" \
  --vnet-name "$VNET_NAME" \
  --name "$WEB_SUBNET_NAME" \
  --nat-gateway "$NAT_GATEWAY_NAME"

echo "Prerequisites ready: $RESOURCE_GROUP / $VNET_NAME ($LOCATION) — outbound access via $NAT_GATEWAY_NAME"
