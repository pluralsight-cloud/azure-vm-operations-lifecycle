#!/usr/bin/env bash
# Module 5 — capture a reusable image and launch a successor.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
LOCATION="westus2"
SOURCE_VM="vm-globomantics-web"
SOURCE_DATA_DISK="disk-globomantics-data-01"
GALLERY="gal_globomantics"
IMAGE_DEF="img-globomantics-web"
VERSION="1.0.0"

# Install the real application onto the source BEFORE freezing it into the
# image, so every successor boots running the actual workload — a FastAPI API
# behind nginx, with a browser frontend — not Module 1's placeholder page.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$SOURCE_VM" --command-id RunShellScript \
  --scripts @app/install-app.sh
# Confirm the app answers before capturing anything from it.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$SOURCE_VM" --command-id RunShellScript \
  --scripts "systemctl is-active globomantics-api nginx; curl -fsS http://localhost/health; curl -fsS http://localhost/api/message"

# 0) Detach the Premium SSD v2 data disk BEFORE generalizing — Compute
#    Gallery image versions can't include Premium SSD v2 disks.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$SOURCE_VM" --command-id RunShellScript \
  --scripts "sudo sync && sudo umount /datadrive"
az vm disk detach -g "$RESOURCE_GROUP" --vm-name "$SOURCE_VM" --name "$SOURCE_DATA_DISK"

# 1) Generalize the known-good VM. One-way: +user strips the last admin
#    account and machine identity so the image is safe to reuse; -force skips
#    the confirmation prompt. This clears the obvious machine identity, but
#    doesn't guarantee every secret/log/credential is gone — verify separately.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$SOURCE_VM" --command-id RunShellScript \
  --scripts "sudo waagent -deprovision+user -force"
az vm deallocate -g "$RESOURCE_GROUP" -n "$SOURCE_VM"
az vm generalize  -g "$RESOURCE_GROUP" -n "$SOURCE_VM"

# 2) Gallery + image definition. The SOURCE VM is a Trusted Launch VM, so the
#    definition MUST be SecurityType=TrustedLaunch. TrustedLaunchSupported is
#    only for a non-Trusted-Launch Gen2 source and fails image-version create
#    with a "(Conflict) ... contains TrustedLaunch ... security data" error.
#    Security type is immutable: delete + recreate the definition if it already
#    exists as TrustedLaunchSupported.
az sig create -g "$RESOURCE_GROUP" --gallery-name "$GALLERY"
az sig image-definition create -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" \
  --publisher Globomantics --offer lob --sku ubuntu-24_04 \
  --os-type Linux --hyper-v-generation V2 \
  --features SecurityType=TrustedLaunch

# 3) Image version 1.0.0 captured from the now-generalized, disk-detached VM,
#    replicated to 2 regions.
az sig image-version create -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version "$VERSION" \
  --virtual-machine "$(az vm show -g "$RESOURCE_GROUP" -n "$SOURCE_VM" --query id -o tsv)" \
  --target-regions westus2=2 westus3=1

# Validate before relying on it.
az sig image-version show -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version "$VERSION" \
  --query "{state:provisioningState, regions:publishingProfile.targetRegions[].name}" -o json

# 4) Successor from the image — nginx baked in. Security type is set
#    EXPLICITLY on the CLI too, not left to whatever this subscription
#    currently defaults new Gen2 VMs to.
imgId=$(az sig image-version show -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version "$VERSION" --query id -o tsv)
az vm create -g "$RESOURCE_GROUP" -n vm-globomantics-web-02 --image "$imgId" \
  --size Standard_D2ds_v5 --zone 1 --vnet-name vnet-globomantics-prod --subnet snet-web \
  --nsg nsg-globomantics-web --public-ip-address "" --assign-identity '[system]' \
  --admin-username globomanticsadmin --generate-ssh-keys \
  --security-type TrustedLaunch --enable-secure-boot true --enable-vtpm true

# The successor's NIC also needs to join the ASG Module 3's rules target. You
# can do this inline on az vm create with --asgs; here it's a separate nic
# ip-config update to show how you'd add an already-running VM's NIC to a group.
nicId=$(az vm show -g "$RESOURCE_GROUP" -n vm-globomantics-web-02 \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)
az network nic ip-config update -g "$RESOURCE_GROUP" --nic-name "$(basename "$nicId")" \
  -n ipconfig1 --application-security-groups asg-globomantics-web
