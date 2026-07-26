#!/usr/bin/env bash
# Module 3 — route the symptom to the right plane.
# Pre-staged (see 00-prereqs.sh): vm-globomantics-partner, a real VM in the
# same VNet/subnet but excluded from every ASG, and the Blob Data Reader role
# accidentally assigned to the wrong storage account.
set -euo pipefail

RESOURCE_GROUP="rg-globomantics-prod"
VM="vm-globomantics-web"

# --- PRE-STAGING (run once, first, AFTER 04-workload-identity.sh has
# granted the correct Storage Blob Data Reader assignment) ---
# Moves that grant off stglobomanticslob and onto stglobomantics-wrong, which
# is the authorization failure this step diagnoses. Uncomment to (re)stage it.
# pid=$(az vm identity show -g "$RESOURCE_GROUP" -n "$VM" --query principalId -o tsv)
# correctSaId=$(az storage account show -g "$RESOURCE_GROUP" -n stglobomanticslob --query id -o tsv)
# wrongSaId=$(az storage account show -g "$RESOURCE_GROUP" -n stglobomantics-wrong --query id -o tsv)
# az role assignment delete --assignee-object-id "$pid" --role "Storage Blob Data Reader" --scope "$correctSaId"
# az role assignment create --assignee-object-id "$pid" --assignee-principal-type ServicePrincipal \
#   --role "Storage Blob Data Reader" --scope "$wrongSaId"

nic=$(az vm show -g "$RESOURCE_GROUP" -n "$VM" \
  --query "networkProfile.networkInterfaces[0].id" -o tsv)
partnerIp=$(az vm list-ip-addresses -g "$RESOURCE_GROUP" -n vm-globomantics-partner \
  --query "[0].virtualMachine.network.privateIpAddresses[0]" -o tsv)

# Failure 1 — network: vm-globomantics-partner has a real route to the web VM
# (same VNet/subnet) but isn't in asg-globomantics-clients, so no allow rule
# covers it — the platform's default-deny inbound behavior applies.
# Remote port "*" is required (not "0") for Inbound test-ip-flow checks.
az network watcher test-ip-flow -g "$RESOURCE_GROUP" --vm "$VM" --nic "${nic##*/}" \
  --direction Inbound --protocol TCP --local 10.100.1.4:80 --remote "${partnerIp}:*"

# Next hop runs FROM the unauthorized source TOWARD the web VM — this
# confirms the route exists, so the deny above is a security-rule decision,
# not a routing gap. (Next Hop evaluates FROM --vm TOWARD --dest-ip; running
# it from the web VM outward, as in an earlier draft, answers the wrong
# question.)
az network watcher show-next-hop -g "$RESOURCE_GROUP" --vm vm-globomantics-partner \
  --source-ip "$partnerIp" --dest-ip 10.100.1.4

# Failure 2 — identity: is it the firewall, or RBAC? Check the IMDS token first.
# IMDS MUST be queried with the proxy bypassed (--noproxy "*").
az vm run-command invoke -g "$RESOURCE_GROUP" -n "$VM" --command-id RunShellScript --scripts \
  "curl -s -o /dev/null -w 'HTTP %{http_code}\n' -H Metadata:true --noproxy '*' 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/'"

# Token succeeded — that proves authentication only. Now attempt the actual
# operation, still signed in AS the identity (same Bastion session as step 4/5).
az login --identity
az storage blob list --account-name stglobomanticslob --container-name lob-data \
  --auth-mode login -o table
# Fails with a Storage-side 403 — the request reached Storage, so this is an
# authorization problem, not a network or authentication one. Check what the
# role authorizes AT THE STORAGE ACCOUNT WE EXPECT first, rather than
# scrolling every assignment on the identity.
pid=$(az vm identity show -g "$RESOURCE_GROUP" -n "$VM" --query principalId -o tsv)
saId=$(az storage account show -g "$RESOURCE_GROUP" -n stglobomanticslob --query id -o tsv)
az role assignment list --assignee-object-id "$pid" --scope "$saId" --include-inherited -o table
# Comes back empty at that scope — so where did the assignment actually go?
az role assignment list --assignee-object-id "$pid" -o table
# Reveals: Storage Blob Data Reader on stglobomantics-wrong — NOT stglobomanticslob
