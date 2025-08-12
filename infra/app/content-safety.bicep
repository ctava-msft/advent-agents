@description('Azure region of the deployment')
param location string

@description('Tags to add to the resources')
param tags object

@description('Content Safety service name')
param contentSafetyName string

@description('Content Safety API pricing tier')
@allowed(['F0', 'S0'])
param sku string = 'S0'

resource contentSafetyService 'Microsoft.CognitiveServices/accounts@2023-10-01-preview' = {
  name: contentSafetyName
  location: location
  tags: tags
  sku: {
    name: sku
  }
  kind: 'ContentSafety'
  properties: {
    publicNetworkAccess: 'Enabled'
    networkAcls: {
      defaultAction: 'Allow'
    }
    customSubDomainName: toLower(contentSafetyName)
  }
}

output contentSafetyName string = contentSafetyService.name
output contentSafetyId string = contentSafetyService.id
output endpoint string = contentSafetyService.properties.endpoint
// Note: Removed key output to avoid security warning - keys should be retrieved securely within modules that need them
