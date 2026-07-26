# Module 1 — Configuring an Azure VM for a real workload

This module configures an Azure VM for a real workload: confirming the size and
image, creating the VM with identity, network controls, and storage, then
bootstrapping, tagging, and verifying it. Every step has a Bash script (`.sh`,
Azure CLI) and a PowerShell script (`.ps1`, Az module) that do the same thing.

## Folder structure

```
module-01-configure-a-vm/
├── README.md
├── cloud-init-web.yaml
└── scripts/
    ├── 00-optional-public-ip-alternative.sh
    ├── 00-optional-public-ip-alternative.ps1
    ├── 01-confirm-size-and-image.sh
    ├── 01-confirm-size-and-image.ps1
    ├── 02-create-vm.sh
    ├── 02-create-vm.ps1
    ├── 03-bootstrap-and-tag.sh
    ├── 03-bootstrap-and-tag.ps1
    ├── 04-verify-configuration.sh
    └── 04-verify-configuration.ps1
```
