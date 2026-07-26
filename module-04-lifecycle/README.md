# Module 4 — Managing the VM lifecycle

This module manages the lifecycle of `vm-globomantics-web` — secured in Module
3, still `Standard_D2ds_v5` with its Premium SSD v2 data disk from Module 1. It
covers power transitions and the billing trap, volatile vs. persistent storage,
preserving data across changes, and recovering from backup. Every step has a
Bash script (`.sh`, Azure CLI) and a PowerShell script (`.ps1`, Az module) that
do the same thing.

## Folder structure

```
module-04-lifecycle/
├── README.md
└── scripts/
    ├── 01-mount-data-disk.sh
    ├── 01-mount-data-disk.ps1
    ├── 02-power-transitions.sh
    ├── 02-power-transitions.ps1
    ├── 03-volatile-vs-persistent.sh
    ├── 03-volatile-vs-persistent.ps1
    ├── 04-preserve-data.sh
    ├── 04-preserve-data.ps1
    ├── 05-recover-from-backup.sh
    └── 05-recover-from-backup.ps1
```
