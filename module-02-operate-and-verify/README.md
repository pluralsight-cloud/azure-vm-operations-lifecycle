# Module 2 — Operating and verifying a running VM

This module operates and verifies the running `vm-globomantics-web` from Module
1 — nothing is rebuilt. It covers health and reachability checks, boot
diagnostics, monitoring, and diagnosing and fixing a staged failure. Every step
has a Bash script (`.sh`, Azure CLI) and a PowerShell script (`.ps1`, Az module)
that do the same thing.

## Folder structure

```
module-02-operate-and-verify/
├── README.md
└── scripts/
    ├── 00-prereqs.sh
    ├── 00-prereqs.ps1
    ├── 02-confirm-health.sh
    ├── 02-confirm-health.ps1
    ├── 03-boot-diagnostics.sh
    ├── 03-boot-diagnostics.ps1
    ├── 04-monitor.sh
    ├── 04-monitor.ps1
    ├── 05-diagnose.sh
    ├── 05-diagnose.ps1
    ├── 06-apply-fix.sh
    └── 06-apply-fix.ps1
```
