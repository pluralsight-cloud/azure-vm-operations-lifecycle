#!/usr/bin/env bash
# Module 2, step 0 — pre-build the helpers this module assumes already exist.
# Run once, after Module 1's build, before the rest of this module's scripts.
#
# Creates:
#   - vm-globomantics-jump       a small PRIVATE helper VM (static IP
#                                10.100.1.10) used ONLY as a reachability test
#                                source — it runs none of Globomantics' workload
#   - the Network Watcher agent on the jump VM, so test-connectivity /
#     test-ip-flow can be sourced from it
#   - DenyWebInbound on nsg-globomantics-web — the deliberate failure this
#     module diagnoses in steps 4-5 and fixes in step 5
#   - law-globomantics             a Log Analytics workspace, and
#   - dcr-globomantics-linux       a Data Collection Rule (Syslog + Linux perf
#                                  counters) targeting it — the monitoring step
#                                  (04-monitor) just associates this DCR to the VM.
set -euo pipefail

RG="rg-globomantics-prod"
LOC="westus2"
VNET="vnet-globomantics-prod"
SUBNET="snet-web"
WEB_VM="vm-globomantics-web"
WEB_NSG="nsg-globomantics-web"
JUMP="vm-globomantics-jump"
JUMP_NIC="nic-globomantics-jump"
JUMP_IP="10.100.1.10"
LAW="law-globomantics"
DCR="dcr-globomantics-linux"

# --- Inherited from Module 1: verify, don't silently assume ---
az vm show -g "$RG" -n "$WEB_VM" >/dev/null 2>&1 \
  || { echo "MISSING: $WEB_VM (build Module 1 first)"; exit 1; }
az network nsg show -g "$RG" -n "$WEB_NSG" >/dev/null 2>&1 \
  || { echo "MISSING: $WEB_NSG (build Module 1 first)"; exit 1; }

# --- The jump box's NIC: static private IP, and no NSG of its own (it's a test
#     SOURCE, not a target) ---
if ! az network nic show -g "$RG" -n "$JUMP_NIC" >/dev/null 2>&1; then
  SUBNET_ID="$(az network vnet subnet show -g "$RG" --vnet-name "$VNET" -n "$SUBNET" --query id -o tsv)"
  az network nic create -g "$RG" -n "$JUMP_NIC" \
    --subnet "$SUBNET_ID" \
    --private-ip-address "$JUMP_IP"
fi

# --- The jump VM itself: private, key auth, using the NIC above ---
if ! az vm show -g "$RG" -n "$JUMP" >/dev/null 2>&1; then
  az vm create -g "$RG" -n "$JUMP" \
    --image Ubuntu2404 --size Standard_B1s \
    --nics "$JUMP_NIC" \
    --admin-username globomanticsadmin --generate-ssh-keys \
    --tags env=prod purpose=reachability-test-source
fi

# --- Network Watcher agent on the SOURCE VM only ---
az vm extension set -g "$RG" --vm-name "$JUMP" \
  --name NetworkWatcherAgentLinux --publisher Microsoft.Azure.NetworkWatcher --version 1.4

# --- The deliberate failure this module diagnoses: deny TCP 80 inbound on the
#     web VM's NSG (priority 200). Step 5 fixes it with a scoped allow rule. ---
az network nsg rule show -g "$RG" --nsg-name "$WEB_NSG" -n DenyWebInbound >/dev/null 2>&1 \
  || az network nsg rule create -g "$RG" --nsg-name "$WEB_NSG" \
       -n DenyWebInbound --priority 200 --direction Inbound --access Deny \
       --protocol Tcp --destination-port-ranges 80

# --- Monitoring destinations for the monitoring step (04-monitor): a Log Analytics
#     workspace and a DCR (Syslog + Linux perf counters). Created here so
#     04-monitor can simply associate the DCR to the VM. ---
az monitor log-analytics workspace show -g "$RG" -n "$LAW" >/dev/null 2>&1 \
  || az monitor log-analytics workspace create -g "$RG" -n "$LAW" -l "$LOC" -o none
LAW_ID="$(az monitor log-analytics workspace show -g "$RG" -n "$LAW" --query id -o tsv)"

if ! az monitor data-collection rule show -g "$RG" -n "$DCR" >/dev/null 2>&1; then
  DCR_FILE="$(mktemp)"
  cat > "$DCR_FILE" <<'JSON'
{
  "properties": {
    "dataSources": {
      "performanceCounters": [
        {
          "name": "perfCounters",
          "streams": ["Microsoft-Perf"],
          "samplingFrequencyInSeconds": 60,
          "counterSpecifiers": [
            "Processor(*)\\% Processor Time",
            "Memory(*)\\% Used Memory",
            "Logical Disk(*)\\% Used Space"
          ]
        }
      ],
      "syslog": [
        {
          "name": "syslogBase",
          "streams": ["Microsoft-Syslog"],
          "facilityNames": ["*"],
          "logLevels": ["Warning","Error","Critical","Alert","Emergency"]
        }
      ]
    },
    "destinations": {
      "logAnalytics": [
        { "workspaceResourceId": "__LAW_ID__", "name": "law-dest" }
      ]
    },
    "dataFlows": [
      { "streams": ["Microsoft-Perf","Microsoft-Syslog"], "destinations": ["law-dest"] }
    ]
  }
}
JSON
  sed -i.bak "s#__LAW_ID__#${LAW_ID}#" "$DCR_FILE"
  az monitor data-collection rule create -g "$RG" -n "$DCR" -l "$LOC" --rule-file "$DCR_FILE" -o none
  rm -f "$DCR_FILE" "$DCR_FILE.bak"
fi

echo "Module 2 prerequisites ready: $JUMP ($JUMP_IP); DenyWebInbound staged on $WEB_NSG."
echo "Monitoring destinations ready: $LAW + $DCR (Syslog + perf counters) for step 3."
