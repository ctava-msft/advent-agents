@description('Azure region of the deployment')
param location string

@description('Tags to add to the resources')
param tags object

@description('Bing Search service name')
param searchServiceName string

@description('Bing Search API pricing tier')
@allowed(['F1', 'S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7', 'S8', 'S9'])
param sku string = 'S1'

// Bing Search API v7 requires specific configuration
resource bingSearchService 'Microsoft.CognitiveServices/accounts@2023-10-01-preview' = {
  name: searchServiceName
  location: 'global' // Bing Search must be deployed in global region
  tags: tags
  sku: {
    name: sku
  }
  kind: 'Bing.Search' // Use the basic Bing.Search kind
  properties: {
    publicNetworkAccess: 'Enabled'
    networkAcls: {
      defaultAction: 'Allow'
    }
    customSubDomainName: toLower(searchServiceName)
  }
}

output searchServiceName string = bingSearchService.name
output searchServiceId string = bingSearchService.id
output searchEndpoint string = 'https://api.bing.microsoft.com/v7.0/search'
output searchKey string = listKeys(bingSearchService.id, '2023-10-01-preview').key1
output searchKey string = listKeys(bingSearchService.id, '2023-10-01-preview').key1
