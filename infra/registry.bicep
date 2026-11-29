// Container registry for the Dienstplanner images. Deployed first, because the
// images must exist before the app can start.
@description('Short unique suffix for this environment: 3-12 lowercase letters or digits.')
@minLength(3)
@maxLength(12)
param naam string

param locatie string = resourceGroup().location

resource registry 'Microsoft.ContainerRegistry/registries@2025-04-01' = {
  name: 'acr${naam}${uniqueString(resourceGroup().id)}'
  location: locatie
  sku: {
    name: 'Basic'
  }
  properties: {
    // The app pulls with the admin account, so the pipeline needs no role assignment.
    adminUserEnabled: true
    anonymousPullEnabled: false
  }
}

output registryNaam string = registry.name
output loginServer string = registry.properties.loginServer
