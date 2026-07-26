#!/usr/bin/env bash
# Module 2 — localize failures to a fault class before touching
# anything. This module's box has THREE independent problems, one per fault
# class, and this step names each without fixing any:
#   1. Network      — DenyWebInbound blocks TCP 80 (staged in 00-prereqs)
#   2. Saturation   — the OS disk is full            (staged below, first)
#   3. Guest / app  — nginx is stopped               (staged below, first)
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"
JUMP="vm-globomantics-jump"

# Resolve the two private IPs this diagnosis runs between, so nothing here
# is a magic number: the web VM is the target on :80, the jump box is the client
# we tested from in 02-confirm-health.
WEB_IP="$(az vm list-ip-addresses -g "$RG" -n "$VM" \
  --query "[0].virtualMachine.network.privateIpAddresses[0]" -o tsv)"
JUMP_IP="$(az vm list-ip-addresses -g "$RG" -n "$JUMP" \
  --query "[0].virtualMachine.network.privateIpAddresses[0]" -o tsv)"
# Expect: WEB_IP=10.100.1.4  JUMP_IP=10.100.1.10

# ---------------------------------------------------------------------------
# ARRANGE (first) — stage the saturation and guest/app failures on top of
# the network block already staged in 00-prereqs. Run ONCE, AFTER 04-monitor
#  so the monitoring step's package installs still
# had a healthy disk. Idempotent: the balloon file is only created if absent.
#   - Saturation:  fill the OS disk to ~99% (leaves ~300 MB headroom so the VM
#                  stays operable) with a balloon file.
#   - Guest/app:   stop nginx so nothing is listening on port 80 in-guest.
# ---------------------------------------------------------------------------
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts 'set -e
if [ ! -f /var/globomantics-balloon.img ]; then
  avail=$(df --output=avail -BM / | tail -1 | tr -dc "0-9")
  fill=$((avail - 300))
  [ "$fill" -gt 0 ] && fallocate -l "${fill}M" /var/globomantics-balloon.img
fi
systemctl stop nginx'

# ===========================================================================
# DIAGNOSE (FIRST) — name each cause, change nothing.
# ===========================================================================

# Resolve the VM's NIC once — reused by both network checks below.
NIC_ID="$(az vm show -g "$RG" -n "$VM" \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)"

# 1) NETWORK — is traffic to port 80 allowed, and which rule decides? IP flow
#    verify names the deciding rule; --nic disambiguates the VM's interface.
az network watcher test-ip-flow -g "$RG" --vm "$VM" --nic "${NIC_ID##*/}" \
  --direction Inbound --protocol TCP \
  --local "${WEB_IP}:80" --remote "${JUMP_IP}:*"
# Expect: Deny, rule DenyWebInbound

# The merged NSG view actually applied to the NIC (subnet + NIC combined).
az network nic list-effective-nsg --name "${NIC_ID##*/}" -g "$RG" -o json

# 2) SATURATION — in-guest snapshot, no SSH. df now shows the root filesystem
#    essentially full: the real saturation this step diagnoses.
#    --query "value[0].message" -o tsv unwraps the JSON envelope and prints the
#    script's real output as clean lines instead of one escaped \n-filled blob.
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "uptime; free -m; df -h /; dmesg | tail -20" \
  --query "value[0].message" -o tsv
# Expect: df / at ~99% Use% (~300 MB free); dmesg may show hv_storvsc I/O errors

# 3) GUEST / APP — is the web server even running and listening on port 80?
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "systemctl is-active nginx; ss -tlnp | grep ':80 ' || echo 'nothing listening on :80'" \
  --query "value[0].message" -o tsv
# Expect: inactive; nothing listening on :80
