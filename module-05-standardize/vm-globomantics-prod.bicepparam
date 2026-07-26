// vm-globomantics-prod.bicepparam — the fixed part of the launch spec that
// never changes between successors. This file is a STARTING TEMPLATE:
// `imageVersionId` and `adminPublicKey` below are PLACEHOLDERS only, so the
// file compiles standalone (Bicep requires every non-defaulted parameter to
// have an assignment). Each step overwrites this whole file via a heredoc
// with the real deploy-time values (vmName, imageVersionId, adminPublicKey,
// dataDiskMode, existingDataDiskId, baselineVersion) immediately before
// deploying, so every step in Module 5 deploys from — and verifies against —
// the SAME desired state instead of drifting apart. See steps 04–06 for the
// completed versions.
//
// `using none` — NOT a path — because every deploy/what-if call also passes
// --template-file explicitly (the tagged /tmp checkout from 04-version-images onward).
// Azure CLI rejects --template-file together with a .bicepparam that names a
// template in its `using` statement ("Only a .bicep file is allowed with a
// .bicepparam file"). Requires Bicep CLI 0.31.0+ / a recent Az.Resources.
using none

param location = 'westus2'
param vmSize = 'Standard_D2ds_v5'
param zone = '1'
param dataStorageAccountName = 'stglobomanticslob'
param dataKeyVaultName = 'kv-globomantics-lob'
param imageVersionId = 'REPLACE_ME' // placeholder — overwritten by each step's heredoc before deploying
param adminPublicKey = 'REPLACE_ME' // placeholder — overwritten by each step's heredoc before deploying
param baselineVersion = 'REPLACE_ME' // placeholder — overwritten by each step's heredoc before deploying (matches the pinned image version)
