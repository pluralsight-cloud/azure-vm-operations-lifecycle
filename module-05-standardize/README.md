# Module 5 — Standardizing repeatable VM deployments

This module standardizes repeatable VM deployments, using `vm-globomantics-web`
(built and operated in Modules 1–4) as the source of a captured image. It covers
capturing a reusable image, deploying successors as Bicep code, versioning
images and templates, reusing a data disk independently, and verifying and
checking for drift. Every step has a Bash script (`.sh`, Azure CLI) and a
PowerShell script (`.ps1`, Az module) that do the same thing.

## Folder structure

```
module-05-standardize/
├── README.md
├── vm-globomantics.bicep              # VM template
├── vm-globomantics-prod.bicepparam    # deployment parameters
├── app/
│   └── install-app.sh                 # FastAPI + nginx app installer
└── scripts/
    ├── 02-capture-image.sh
    ├── 02-capture-image.ps1
    ├── 03-deploy-bicep.sh
    ├── 03-deploy-bicep.ps1
    ├── 04-version-images.sh
    ├── 04-version-images.ps1
    ├── 05-reuse-data-disk.sh
    ├── 05-reuse-data-disk.ps1
    ├── 06-verify-and-drift.sh
    └── 06-verify-and-drift.ps1
```
