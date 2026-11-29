// Test environment for the Dienstplanner: one Container App with the web and
// API containers, reachable only from the allowed addresses.
@description('Short unique suffix for this environment: 3-12 lowercase letters or digits.')
@minLength(3)
@maxLength(12)
param naam string

param locatie string = resourceGroup().location

@description('Name of the registry created by registry.bicep.')
param registryNaam string

param webImage string
param apiImage string

@description('Comma-separated list of addresses or CIDR ranges that may reach the app.')
@minLength(7)
param toegestaanIp string

@allowed([
  'identity'
  'pipeline'
])
param feedbackModus string = 'pipeline'

param azdoOrgUrl string = ''
param azdoProject string = ''

var adressen = [for adres in split(toegestaanIp, ','): trim(adres)]

resource registry 'Microsoft.ContainerRegistry/registries@2025-04-01' existing = {
  name: registryNaam
}

// Creating the environment takes a long time the first time; omgeving.bicep
// can be deployed on its own beforehand.
module omgeving 'omgeving.bicep' = {
  name: 'omgeving-${naam}'
  params: {
    naam: naam
    locatie: locatie
  }
}

resource app 'Microsoft.App/containerApps@2025-07-01' = {
  name: 'ca-dienstplanner-${naam}'
  location: locatie
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    managedEnvironmentId: omgeving.outputs.omgevingId
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: 80
        allowInsecure: false
        ipSecurityRestrictions: [for (adres, i) in adressen: {
          name: 'toegestaan-${i}'
          action: 'Allow'
          ipAddressRange: contains(adres, '/') ? adres : '${adres}/32'
        }]
      }
      registries: [
        {
          server: registry.properties.loginServer
          username: registry.listCredentials().username
          passwordSecretRef: 'registry-wachtwoord'
        }
      ]
      secrets: [
        {
          name: 'registry-wachtwoord'
          value: registry.listCredentials().passwords[0].value
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'web'
          image: webImage
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            {
              name: 'API_UPSTREAM'
              value: 'localhost:8080'
            }
          ]
        }
        {
          name: 'api'
          image: apiImage
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
          env: [
            {
              name: 'ConnectionStrings__Default'
              value: 'Data Source=/tmp/dienstplanner.db'
            }
            {
              name: 'TZ'
              value: 'UTC'
            }
            {
              name: 'Feedback__Modus'
              value: feedbackModus
            }
            {
              name: 'Feedback__OrgUrl'
              value: azdoOrgUrl
            }
            {
              name: 'Feedback__Project'
              value: azdoProject
            }
          ]
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
}

output appUrl string = 'https://${app.properties.configuration.ingress.fqdn}'
output principalId string = app.identity.principalId
