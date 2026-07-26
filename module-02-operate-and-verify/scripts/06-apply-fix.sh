#!/usr/bin/env bash
# Module 2 — fix each named cause with the smallest correct
# change (least invasive first), then re-prove health two ways.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
JUMP="vm-globomantics-jump"
NSG="nsg-globomantics-web"
JUMP_IP="10.100.1.10"
WEB_IP="10.100.1.4"

# 1) NETWORK fix — a more-specific allow rule at a LOWER priority number than
#    DenyWebInbound (priority 200); lower number wins within an NSG. Scoped to
#    the client peer's IP, not the whole subnet.
az network nsg rule create -g "$RG" --nsg-name "$NSG" \
  -n AllowWebInbound --priority 100 --direction Inbound --access Allow \
  --protocol Tcp --destination-port-ranges 80 --source-address-prefixes "$JUMP_IP/32"

# Verify right away — re-run the exact IP flow verify from 05-diagnose; it should now
# return Allow, naming AllowWebInbound instead of DenyWebInbound.
NIC_ID="$(az vm show -g "$RG" -n "$VM" \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)"
az network watcher test-ip-flow -g "$RG" --vm "$VM" --nic "${NIC_ID##*/}" \
  --direction Inbound --protocol TCP \
  --local "${WEB_IP}:80" --remote "${JUMP_IP}:*"
# Expect: Allow, rule AllowWebInbound

# 2) SATURATION fix — first find what's eating the disk (sort / by size, biggest
#    first: the culprit file rises to the top), then reclaim it and confirm df
#    dropped back. --query "value[0].message" -o tsv keeps output readable.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "df -h /; echo '--- largest space users under / ---'; sudo du -xah / 2>/dev/null | sort -rh | head -n 10" \
  --query "value[0].message" -o tsv

az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "rm -f /var/globomantics-balloon.img; df -h /" \
  --query "value[0].message" -o tsv

# 3) GUEST/APP fix — start the web server and confirm it's active (in-guest, no
#    login) — the least-invasive correction from the toolkit.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "systemctl start nginx; systemctl is-active nginx"

# RE-PROVE #1 — the exact TCP reachability check from 02-confirm-health.
az network watcher test-connectivity -g "$RG" \
  --source-resource "$JUMP" --dest-resource "$VM" \
  --protocol Tcp --dest-port 80 \
  --query connectionStatus -o tsv
# Expect: Reachable

# RE-PROVE #2 — application level, the layer TCP can't see: HTTP from the jump
# box. Only returns 200 when network, disk, and service are ALL healthy.
az vm run-command invoke -g "$RG" -n "$JUMP" --command-id RunShellScript \
  --scripts "curl -s -o /dev/null -w '%{http_code}\n' http://${WEB_IP}"
# Expect: 200

# The rest of the toolkit, for when the cause isn't one of the above:
az vm reapply  -g "$RG" -n "$VM"     # refresh goal state — keeps the temp disk
az vm redeploy -g "$RG" -n "$VM"     # new host — WIPES the temp disk

# Resize: confirm the target is available before committing.
az vm list-vm-resize-options -g "$RG" -n "$VM" -o table
az vm resize -g "$RG" -n "$VM" --size Standard_D4ds_v5
