# Azure Virtual Machine Operations and Lifecycle — Course Files

Companion repository for the Pluralsight course **Azure Virtual Machine
Operations and Lifecycle**. Clone this repo and follow along with the exact
commands used in the course.

**Author:** Majid Hajian

## Before you start

- **This creates real, billable Azure resources** — a virtual machine, a managed
  disk, a virtual network, and related networking resources. Charges start as
  soon as a script creates something, and some resources (disks, reserved IPs)
  keep billing even after the VM is stopped. See **Cleaning up** below.
- You'll need an Azure subscription with permission to create resource groups
  and, within them, virtual networks, virtual machines, managed disks, network
  security groups, and application security groups (Contributor role on the
  subscription or resource group covers all of this).
- Pick one toolchain and stick with it for the whole course — both are kept in
  sync, but scripts within one toolchain aren't meant to be mixed with the other
  mid-module.

  **Bash (macOS, Linux, or WSL/Git Bash on Windows)** — needs the
  [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), signed
  in and pointed at the right subscription:

  ```bash
  az login
  az account show                                # confirm the right tenant/subscription
  az account set --subscription "<name-or-id>"   # if it's not already selected
  ```

  **PowerShell (Windows, or macOS/Linux/WSL with `pwsh`)** — needs the
  [Az PowerShell module](https://learn.microsoft.com/powershell/azure/install-azure-powershell),
  signed in and pointed at the right subscription:

  ```powershell
  Connect-AzAccount
  Get-AzContext                                  # confirm the right tenant/subscription
  Set-AzContext -Subscription "<name-or-id>"     # if it's not already selected
  ```

- The region used throughout (`westus2`) and the exact VM size may run into
  subscription quota or regional capacity limits outside the author's own
  subscription. If a script fails on quota or capacity, request a quota
  increase, try a different zone, or substitute a same-family size (for example
  `Standard_D2s_v5`) and continue.

## Structure

```
shared/                        Prerequisites shared by every module (resource group, VNet)
module-01-configure-a-vm/      Module 1 — Configuring an Azure VM for a real workload
module-02-operate-and-verify/  Module 2 — Operating and verifying a running VM
module-03-secure-access/       Module 3 — Securing access to the VM
module-04-lifecycle/           Module 4 — Managing the VM lifecycle
module-05-standardize/         Module 5 — Standardizing repeatable VM deployments
```

Every script has both a `.sh` (Bash/Azure CLI) and a `.ps1` (PowerShell/Az
module) version, doing the same thing. Work through the module folders in order
— each one continues on the same VM the last one built; none of them rebuild
from scratch.

## Getting started

**Bash:**

1. Clone the repo, open a terminal in its root, and make every script executable
   (one time):

   ```bash
   chmod +x shared/*.sh module-0*/scripts/*.sh
   ```

2. Run the shared setup once. It creates the resource group and virtual network
   every module reuses, and is safe to re-run — it won't duplicate anything:

   ```bash
   ./shared/setup-prereqs.sh
   ```

3. Work through `module-01-configure-a-vm/`, then
   `module-02-operate-and-verify/`, `module-03-secure-access/`,
   `module-04-lifecycle/`, and `module-05-standardize/` in that order, following
   each module's own README:

   ```bash
   cd module-01-configure-a-vm
   ```

**PowerShell:**

1. Clone the repo and open a PowerShell prompt in its root.
2. Run the shared setup once (safe to re-run — it won't duplicate anything):

   ```powershell
   ./shared/setup-prereqs.ps1
   ```

3. Work through the same five module folders, in the same order, following each
   module's own README:

   ```powershell
   cd module-01-configure-a-vm
   ```

Each script only changes anything when you run it directly — read any script
before running it if you want to see exactly what it will do.

## Cleaning up

- **Continuing to the next module?** Leave everything as is, or pause compute
  billing without losing anything (the disk and network still bill, but the VM's
  compute charge stops):

  ```bash
  az vm deallocate -g rg-globomantics-prod -n vm-globomantics-web
  ```

  ```powershell
  Stop-AzVM -ResourceGroupName rg-globomantics-prod -Name vm-globomantics-web
  ```

- **Done with the whole course?** Delete everything in one step:

  ```bash
  az group delete -g rg-globomantics-prod --yes --no-wait
  ```

  ```powershell
  Remove-AzResourceGroup -Name rg-globomantics-prod -Force -AsJob
  ```
