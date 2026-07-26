// vm-globomantics.bicep — complete, deployable launch spec for Module 5.
// Zoned Trusted-Launch successor from a gallery image version, with a data
// disk that is one of: none, a new empty PSSDv2 disk, an existing disk attached
// by ID, or a disk created from a snapshot (05-reuse-data-disk) — one at a time, all at
// LUN 0, and auto-mounted in-guest by a CustomScript extension.

@description('Region; must match the existing VNet/subnet and support PSSDv2 + AZs.')
param location string = 'westus2'

@description('Successor VM name (web-03 in 03-deploy-bicep, web-04 in 04-version-images onward).')
param vmName string = 'vm-globomantics-web-03'

param vmSize string = 'Standard_D2ds_v5'

@description('Availability zone. PSSDv2 data disks require a zonal VM.')
param zone string = '1'

@description('Full resource ID of the gallery image version to pin, e.g. .../galleries/gal_globomantics/images/img-globomantics-web/versions/1.0.0')
param imageVersionId string

@description('Local admin username for the VM.')
param adminUsername string = 'globomanticsadmin'

@description('SSH public key for globomanticsadmin.')
@secure()
param adminPublicKey string

@description('Data disk strategy: none (no data disk yet), new (empty PSSDv2 disk), existing (attach a restored disk by ID), or fromSnapshot (create a PSSDv2 disk from a snapshot, then attach it). One at a time, all at LUN 0.')
@allowed(['none', 'new', 'existing', 'fromSnapshot'])
param dataDiskMode string = 'none'

@description('Resource ID of an existing (restored) data disk to attach at LUN 0. Required when dataDiskMode is "existing".')
param existingDataDiskId string = ''

@description('Resource ID of the snapshot to create the data disk from. Required when dataDiskMode is "fromSnapshot".')
param dataDiskSnapshotId string = ''

@description('Existing storage account this VM\'s identity needs data-plane read access to, matching Module 3\'s least-privilege grant.')
param dataStorageAccountName string = 'stglobomanticslob'

@description('Existing Key Vault this VM\'s identity needs Secrets User access to, matching Module 3\'s least-privilege grant. The workload still reads lob-api-key at runtime, so the successor must carry this grant too — not just the storage grant.')
param dataKeyVaultName string = 'kv-globomantics-lob'

@description('Baseline/image version this successor was launched from — a harmless, template-managed tag used to demonstrate drift detection in 06-verify-and-drift without touching identity or RBAC.')
param baselineVersion string = '1.0.0'

// Existing network resources created in earlier modules.
resource subnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' existing = {
  name: 'vnet-globomantics-prod/snet-web'
}
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' existing = {
  name: 'nsg-globomantics-web'
}
resource asg 'Microsoft.Network/applicationSecurityGroups@2024-05-01' existing = {
  name: 'asg-globomantics-web'
}
resource dataStorageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: dataStorageAccountName
}
resource dataKeyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: dataKeyVaultName
}

resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${vmName}'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          subnet: { id: subnet.id }
          applicationSecurityGroups: [{ id: asg.id }]
        }
      }
    ]
    networkSecurityGroup: { id: nsg.id }
  }
}

// fromSnapshot: create a zonal PSSDv2 data disk by COPYING the snapshot, then
// attach it below. The deploy returns once the disk is provisioned; Azure keeps
// hydrating it in the background (attachable meanwhile, at reduced performance).
resource restoredDisk 'Microsoft.Compute/disks@2024-03-02' = if (dataDiskMode == 'fromSnapshot') {
  name: 'disk-${vmName}-data'
  location: location
  sku: { name: 'PremiumV2_LRS' }
  zones: [zone]
  properties: {
    creationData: {
      createOption: 'Copy'
      sourceResourceId: dataDiskSnapshotId
    }
  }
}

var newDataDisk = [
  {
    lun: 0
    createOption: 'Empty'
    diskSizeGB: 128
    caching: 'None' // PSSDv2 supports None only
    managedDisk: { storageAccountType: 'PremiumV2_LRS' }
  }
]
var restoredDataDisk = [
  {
    lun: 0
    createOption: 'Attach'
    caching: 'None'
    managedDisk: { id: existingDataDiskId }
  }
]

var fromSnapshotDataDisk = [
  {
    lun: 0
    createOption: 'Attach'
    caching: 'None'
    managedDisk: { id: restoredDisk.id }
  }
]

var dataDisks = dataDiskMode == 'existing'
  ? restoredDataDisk
  : dataDiskMode == 'new' ? newDataDisk : dataDiskMode == 'fromSnapshot' ? fromSnapshotDataDisk : []

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: vmName
  location: location
  zones: [zone] // zonal → required for PSSDv2
  identity: { type: 'SystemAssigned' }
  tags: {
    baselineVersion: baselineVersion
    managedBy: 'bicep'
  }
  properties: {
    hardwareProfile: { vmSize: vmSize }
    storageProfile: {
      imageReference: { id: imageVersionId }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: { storageAccountType: 'Premium_LRS' } // PSSDv2 can't be OS disk
      }
      dataDisks: dataDisks
    }
    // Explicit, not assumed: some subscriptions now default Gen2 deployments to
    // Trusted Launch even without this block, so omitting it is no longer a
    // reliable way to prove the contrast. Declaring it here keeps the intended
    // posture visible in code and independent of whatever the platform default
    // happens to be today.
    securityProfile: {
      securityType: 'TrustedLaunch'
      uefiSettings: { secureBootEnabled: true, vTpmEnabled: true }
    }
    osProfile: {
      computerName: vmName
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: adminPublicKey
            }
          ]
        }
      }
    }
    networkProfile: {
      networkInterfaces: [{ id: nic.id }]
    }
  }
}

// Each successor gets its OWN system-assigned identity — Module 3's grants to
// the original vm-globomantics-web do not carry over. Re-declaring BOTH of
// Module 3's least-privilege grants here keeps the secured baseline fully
// reproducible, not just the compute — the workload still reads lob-api-key
// from Key Vault at runtime, so Storage alone would leave it half-secured.
resource blobReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(dataStorageAccount.id, vm.id, 'Storage Blob Data Reader')
  scope: dataStorageAccount
  properties: {
    principalId: vm.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'
    )
  }
}

resource keyVaultSecretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(dataKeyVault.id, vm.id, 'Key Vault Secrets User')
  scope: dataKeyVault
  properties: {
    principalId: vm.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '4633458b-17de-408a-b874-0445c86b69e6'
    )
  }
}

// Auto-mount the data disk in-guest, declaratively, so the successor comes up
// with /datadrive ready without any manual step. Idempotent and safe:
//   - if /datadrive is already mounted (e.g. a restored/fromSnapshot disk that
//     the image's label-based fstab entry already mounted), it exits at once;
//   - it formats ONLY a disk with no filesystem (the empty 'new' case) and
//     NEVER a restored one, so data is never destroyed;
//   - it writes a boot-safe fstab entry (nofail) and mounts.
// Skipped entirely when there is no data disk (dataDiskMode == 'none').
var mountDataDiskScript = '''#!/bin/bash
set -euo pipefail
DEV=/dev/disk/azure/scsi1/lun0
MOUNT=/datadrive
mkdir -p "$MOUNT"
if mountpoint -q "$MOUNT"; then exit 0; fi
for i in $(seq 1 30); do
  if [ -e "$DEV" ]; then break; fi
  sleep 2
done
REAL="$(readlink -f "$DEV")"
if ! blkid "$REAL" >/dev/null 2>&1; then
  mkfs.ext4 -L datadrive "$REAL"
fi
UUID="$(blkid -s UUID -o value "$REAL")"
if ! grep -q "$MOUNT" /etc/fstab; then
  echo "UUID=$UUID $MOUNT ext4 defaults,nofail 0 2" >> /etc/fstab
fi
mount -a
'''

resource mountDataDisk 'Microsoft.Compute/virtualMachines/extensions@2024-07-01' = if (dataDiskMode != 'none') {
  parent: vm
  name: 'mount-datadrive'
  location: location
  properties: {
    publisher: 'Microsoft.Azure.Extensions'
    type: 'CustomScript'
    typeHandlerVersion: '2.1'
    autoUpgradeMinorVersion: true
    settings: {
      script: base64(mountDataDiskScript)
    }
  }
}
