#!/usr/bin/env bash
# Module 5 — change and generalize the BUILDER (web-03, not
# the already-generalized original source), publish 1.1.0 from it, exclude
# 1.0.0 from 'latest', version the TEMPLATE with a Git tag, and deploy a NEW
# pinned successor from a shared .bicepparam file.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
GALLERY="gal_globomantics"
IMAGE_DEF="img-globomantics-web"
BUILDER_VM="vm-globomantics-web-03"

# 1) web-03 is the BUILDER for 1.1.0 — vm-globomantics-web was already
#    generalized in 02-capture-image and can't be restarted to take a real patch.
#
#    The change itself is a deterministic BASELINE CONFIG update, not a
#    package upgrade: "--only-upgrade nginx" isn't guaranteed to find a newer
#    package on any given day, and a package bump is a PATCH by
#    this module's own versioning rule, not the MINOR bump 1.1.0 represents.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$BUILDER_VM" --command-id RunShellScript \
  --scripts "echo 'baseline=1.1.0' | sudo tee /var/www/html/version && sudo nginx -t"

# Confirm the change actually landed before capturing anything from this VM.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$BUILDER_VM" --command-id RunShellScript \
  --scripts "curl -fsS http://localhost/version; systemctl is-active nginx"

# 2) Generalize the BUILDER — same one-way step from 02-capture-image, on web-03 this time.
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$BUILDER_VM" --command-id RunShellScript \
  --scripts "sudo waagent -deprovision+user -force"
az vm deallocate -g "$RESOURCE_GROUP" -n "$BUILDER_VM"
az vm generalize  -g "$RESOURCE_GROUP" -n "$BUILDER_VM"

# 3) Patched image version 1.1.0, captured from the now-generalized builder.
az sig image-version create -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version 1.1.0 \
  --virtual-machine "$(az vm show -g "$RESOURCE_GROUP" -n "$BUILDER_VM" --query id -o tsv)" \
  --target-regions westus2=2 westus3=1

# Keep 1.0.0 out of 'latest' WITHOUT deleting it.
# NOTE: 'update' has no --exclude-from-latest flag (that's create-only);
# use --set on the property instead.
az sig image-version update -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version 1.0.0 \
  --set publishingProfile.excludeFromLatest=true

# 4) From here on, deploy from ONE params file instead of loose CLI flags, so
#    later steps verify against the exact same desired state this used.
img110=$(az sig image-version show -g "$RESOURCE_GROUP" --gallery-name "$GALLERY" \
  --gallery-image-definition "$IMAGE_DEF" --gallery-image-version 1.1.0 --query id -o tsv)
sshKey=$(cat ~/.ssh/id_rsa.pub)
cat > vm-globomantics-prod.bicepparam <<EOF
using none
param location = 'westus2'
param vmSize = 'Standard_D2ds_v5'
param zone = '1'
param dataStorageAccountName = 'stglobomanticslob'
param dataKeyVaultName = 'kv-globomantics-lob'
param vmName = 'vm-globomantics-web-04'
param imageVersionId = '$img110'
param adminPublicKey = '$sshKey'
param dataDiskMode = 'none'
param baselineVersion = '1.1.0'
EOF

# 5) Version the TEMPLATE too, not just the image — a tagged commit, checked
#    out by name, so "1.1.0" pins an exact Bicep file, not whatever is on disk.
#    The params file above goes in the SAME commit, so the tag captures both.
git add vm-globomantics.bicep vm-globomantics-prod.bicepparam
git commit -m "Publish VM baseline 1.1.0"
git tag vm-template-1.1.0

# Prove the tag actually resolves to a real, reviewable file before deploying it.
templatePath=/tmp/vm-globomantics-1.1.0.bicep
git show vm-template-1.1.0:vm-globomantics.bicep > "$templatePath"
diff vm-globomantics.bicep "$templatePath" && echo "template matches tag vm-template-1.1.0"

# Deploy from the TAGGED template checkout, pinned to image 1.1.0, as a NEW
# instance — never 'latest' in prod. Pinning changes what a NEW launch gets,
# not an already-running VM's OS disk. Every deployment from here on runs
# from that same tagged checkout.
az deployment group create -g "$RESOURCE_GROUP" --template-file "$templatePath" \
  --parameters vm-globomantics-prod.bicepparam
