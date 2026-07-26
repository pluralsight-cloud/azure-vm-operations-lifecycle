#!/usr/bin/env bash
# Module 2 — below-the-OS diagnostics when SSH is down.
set -euo pipefail

RG="rg-globomantics-prod"
VM="vm-globomantics-web"

# Managed boot diagnostics — no storage account required (managed by default).
az vm boot-diagnostics enable -g "$RG" -n "$VM"

# Pull the serial boot log (or Portal > VM > Help > Boot diagnostics for the
# screenshot). journalctl -b and ip a (run inside the console below) confirm the
# guest booted and the network interface came up.
az vm boot-diagnostics get-boot-log -g "$RG" -n "$VM"

# --- Break-glass credential for the Serial Console ---
# The Serial Console drops you at the guest's login: prompt, which needs a LOCAL
# username + password. A key-only VM (--generate-ssh-keys) has no local
# password, so login fails with a password prompt you can't answer. Fix it
# out-of-band with Run Command (works even when SSH is down): create a
# break-glass account with a password. Set BREAKGLASS_PW in your shell first —
# do NOT hard-code a password in this file.
#   export BREAKGLASS_PW='<StrongPassword>'
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts "useradd -m -s /bin/bash breakglass 2>/dev/null; echo \"breakglass:${BREAKGLASS_PW:?set BREAKGLASS_PW first}\" | chpasswd; usermod -aG sudo breakglass"

# --- Serial Console from the CLI (same ttyS0 as Portal > VM > Help > Serial
#     console). The serial-console extension auto-installs on first use.
#     Log in as 'breakglass' with the password set above, then run:
#       journalctl -b     # this boot's log
#       ip a              # confirm the network interface came up
#     To exit the console: press Ctrl + ] then q.
az serial-console connect -g "$RG" -n "$VM"
