// Container Apps environment for the Dienstplanner. Separate file, so it can be
// created ahead of the first rollout.
@description('Short unique suffix for this environment: 3-12 lowercase letters or digits.')
@minLength(3)
@maxLength(12)
param naam string

param locatie string = resourceGroup().location

resource omgeving 'Microsoft.App/managedEnvironments@2025-07-01' = {
  name: 'cae-${naam}'
  location: locatie
  properties: {}
}

output omgevingId string = omgeving.id
