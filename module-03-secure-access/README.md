# Module 3 — Securing access to the VM

This module secures access to `vm-globomantics-web` — still private-only, still
carrying the system-assigned identity and Premium SSD v2 disk from Module 1. It
covers least-privilege network rules, private admin access with Bastion, a
least-privilege workload identity, path verification, and diagnosing network vs.
identity failures. Every step has a Bash script (`.sh`, Azure CLI) and a
PowerShell script (`.ps1`, Az module) that do the same thing.

## Folder structure

```
module-03-secure-access/
├── README.md
└── scripts/
    ├── 00-prereqs.sh
    ├── 00-prereqs.ps1
    ├── 01-private-endpoints.sh
    ├── 01-private-endpoints.ps1
    ├── 02-restrict-network.sh
    ├── 02-restrict-network.ps1
    ├── 03-private-admin-access.sh
    ├── 03-private-admin-access.ps1
    ├── 04-workload-identity.sh
    ├── 04-workload-identity.ps1
    ├── 05-verify-paths.sh
    ├── 05-verify-paths.ps1
    ├── 06-diagnose-failures.sh
    └── 06-diagnose-failures.ps1
```
