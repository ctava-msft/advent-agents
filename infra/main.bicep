targetScope = 'subscription'

@minLength(1)
@maxLength(64)
@description('Name of the the environment which is used to generate a short unique hash used in all resources.')
param environmentName string

@minLength(1)
@description('Primary location for all resources')
@allowed(['eastus', 'eastus2', 'westus', 'westus2', 'westus3', 'swedencentral'])
@metadata({
  azd: {
    type: 'location'
  }
})
param location string

param apiServiceName string = ''
param apiUserAssignedIdentityName string = ''
param applicationInsightsName string = ''
param logAnalyticsName string = ''
param resourceGroupName string = ''
param storageAccountName string = ''

param stagingContainerName string = 'staging-guidelines'
param apimServiceName string = ''
param cosmosDbName string = ''
param stagingDatabaseName string = 'cancer-staging'
param stagingContainerNameCosmos string = 'staging-records'
param contentSafetyServiceName string = ''

@allowed(['gpt-4o'])
param chatModelName string = 'gpt-4o'

@allowed(['text-embedding-3-small'])
param embeddingModelName string = 'text-embedding-3-small'

var abbrs = loadJsonContent('./abbreviations.json')

var resourceToken = toLower(uniqueString(subscription().id, environmentName, location))
var tags = { 'azd-env-name': environmentName }
var functionAppName = !empty(apiServiceName) ? apiServiceName : '${abbrs.webSitesFunctions}api-${resourceToken}'
var deploymentStorageContainerName = 'app-package-${take(functionAppName, 32)}-${take(toLower(uniqueString(functionAppName, resourceToken)), 7)}'

var storageAccountActualName = !empty(storageAccountName) ? storageAccountName : '${abbrs.storageStorageAccounts}${resourceToken}'
// Removed bingSearchServiceName to fix cycle error

// Organize resources in a resource group
resource rg 'Microsoft.Resources/resourceGroups@2021-04-01' = {
  name: !empty(resourceGroupName) ? resourceGroupName : '${abbrs.resourcesResourceGroups}${environmentName}'
  location: location
  tags: tags
}

// User assigned managed identity to be used by the function app
module apiUserAssignedIdentity 'br/public:avm/res/managed-identity/user-assigned-identity:0.4.1' = {
  name: 'apiUserAssignedIdentity'
  scope: rg
  params: {
    location: location
    tags: tags
    name: !empty(apiUserAssignedIdentityName) ? apiUserAssignedIdentityName : '${abbrs.managedIdentityUserAssignedIdentities}api-${resourceToken}'
  }
}

// Backing storage for Azure Functions api and staging guidelines
module storage 'br/public:avm/res/storage/storage-account:0.8.3' = {
  name: 'storage'
  scope: rg
  params: {
    name: storageAccountActualName
    location: location
    tags: tags
    skuName: 'Standard_LRS'
    blobServices: {
      containers: [
        {name: deploymentStorageContainerName}
        {name: stagingContainerName}
        {name: 'ajcc-guidelines-cache'}
      ]
    }
    publicNetworkAccess: 'Enabled'
    networkAcls: {
      bypass: 'AzureServices'
      defaultAction: 'Allow'
    }
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    minimumTlsVersion: 'TLS1_2'
  }
}

var StorageBlobDataOwner = 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
var StorageQueueDataContributor = '974c5e8b-45b9-4653-ba55-5f855dd0fb88'

// Allow access from api to blob storage using a managed identity
module blobRoleAssignmentApi 'app/rbac/storage-access.bicep' = {
  name: 'blobRoleAssignmentapi'
  scope: rg
  params: {
    storageAccountName: storage.outputs.name
    roleDefinitionID: StorageBlobDataOwner
    principalID: apiUserAssignedIdentity.outputs.principalId
  }
}

// Allow access from api to queue storage using a managed identity
module queueRoleAssignmentApi 'app/rbac/storage-access.bicep' = {
  name: 'queueRoleAssignmentapi'
  scope: rg
  params: {
    storageAccountName: storage.outputs.name
    roleDefinitionID: StorageQueueDataContributor
    principalID: apiUserAssignedIdentity.outputs.principalId
  }
}

// Monitor application with Azure Monitor
module monitoring 'app/monitoring.bicep' = {
  name: 'monitoring'
  scope: rg
  params: {
    location: location
    tags: tags
    logAnalyticsName: !empty(logAnalyticsName) ? logAnalyticsName : '${abbrs.operationalInsightsWorkspaces}${resourceToken}'
    applicationInsightsName: !empty(applicationInsightsName) ? applicationInsightsName : '${abbrs.insightsComponents}${resourceToken}'
  }
}

var MonitoringMetricsPublisher = '3913510d-42f4-4e42-8a64-420c390055eb' // Monitoring Metrics Publisher role ID

// Allow access from api to application insights using a managed identity
module appInsightsRoleAssignmentApi './app/rbac/appinsights-access.bicep' = {
  name: 'appInsightsRoleAssignmentapi'
  scope: rg
  params: {
    appInsightsName: monitoring.outputs.applicationInsightsName
    roleDefinitionID: MonitoringMetricsPublisher
    principalID: apiUserAssignedIdentity.outputs.principalId
  }
}

// Azure OpenAI for cancer staging analysis
module openai './app/ai/cognitive-services.bicep' = {
  name: 'openai'
  scope: rg
  params: {
    location: location
    tags: tags
    chatModelName: chatModelName
    aiServicesName: '${abbrs.cognitiveServicesAccounts}${resourceToken}'
    embeddingModelName: embeddingModelName
  }
}

@description('Enable Bing Search API deployment (optional)')
param enableBingSearch bool = true

// Bing Search API for medical literature search (optional)
module bingSearch './app/bing-search.bicep' = if (enableBingSearch) {
  name: 'bingSearchModule'
  scope: rg
  params: {
    location: 'global' // Bing Search requires global location
    tags: tags
    searchServiceName: '${abbrs.cognitiveServicesAccounts}bing-${resourceToken}'
  }
}

// Cosmos DB for cancer staging data storage
module cosmosDb './app/staging-cosmos-db.bicep' = {
  name: 'cosmosDb'
  scope: rg
  params: { 
    location: location
    tags: tags
    accountName: !empty(cosmosDbName) ? cosmosDbName : '${abbrs.documentDBDatabaseAccounts}${resourceToken}'
    databaseName: stagingDatabaseName
    containerName: stagingContainerNameCosmos
    dataContributorIdentityIds: [
      apiUserAssignedIdentity.outputs.principalId
    ]
  }
}

// Azure Content Safety for API content filtering
module contentSafety './app/content-safety.bicep' = {
  name: 'contentSafety'
  scope: rg
  params: {
    location: location
    tags: tags
    contentSafetyName: !empty(contentSafetyServiceName) ? contentSafetyServiceName : '${abbrs.cognitiveServicesAccounts}safety-${resourceToken}'
  }
}

module api './app/api.bicep' = {
  name: 'api'
  scope: rg
  params: {
    name: functionAppName
    location: location
    tags: tags
    resourceToken: resourceToken
    applicationInsightsName: monitoring.outputs.applicationInsightsName
    storageAccountName: storage.outputs.name
    deploymentStorageContainerName: deploymentStorageContainerName
    identityId: apiUserAssignedIdentity.outputs.resourceId
    identityClientId: apiUserAssignedIdentity.outputs.clientId
    aiServicesId: openai.outputs.aiServicesId
    bingSearchServiceName: enableBingSearch ? bingSearch.outputs.searchServiceName : ''
    appSettings: {
      AZURE_STORAGE_ACCOUNT: storageAccountActualName
      STAGING_CONTAINER_NAME: stagingContainerName
      AZURE_OPENAI_ENDPOINT: openai.outputs.aiServicesEndpoint
      AZURE_CLIENT_ID: apiUserAssignedIdentity.outputs.clientId
      OPENAI_MODEL_NAME: chatModelName
      BING_SEARCH_SERVICE_NAME: enableBingSearch ? bingSearch.outputs.searchServiceName : ''
      BING_SEARCH_KEY: enableBingSearch ? bingSearch.outputs.searchKey : ''
      BING_SEARCH_ENDPOINT: enableBingSearch ? bingSearch.outputs.searchEndpoint : 'https://api.bing.microsoft.com/v7.0/search'
      COSMOS_ENDPOINT: cosmosDb.outputs.documentEndpoint
      COSMOS_DATABASE_NAME: stagingDatabaseName
      COSMOS_CONTAINER_NAME: stagingContainerNameCosmos
    }
  }
  dependsOn: [
    blobRoleAssignmentApi
    queueRoleAssignmentApi
    appInsightsRoleAssignmentApi
    aiProjectRoleAssignment
  ]
}

// Azure AI Hub and Project for staging analysis
module aiProject './app/ai/ai-project.bicep' = {
  name: 'aiProject'
  scope: rg
  params: {
    location: location
    tags: tags
    aiHubName: '${abbrs.machineLearningServicesWorkspaces}hub-${resourceToken}'
    aiProjectName: '${abbrs.machineLearningServicesWorkspaces}proj-${resourceToken}'
    storageAccountId: storage.outputs.resourceId
    keyVaultName: '${abbrs.keyVaultVaults}${resourceToken}'
    aiServicesEndpoint: openai.outputs.aiServicesEndpoint
    aiServicesId: openai.outputs.aiServicesId
  }
}

// Allow access from api to AI Project
var AzureAiDeveloper = '64702f94-c441-49e6-a78b-ef80e0188fee'
module aiProjectRoleAssignment 'app/rbac/ai-project-access.bicep' = {
  name: 'aiProjectRoleAssignment'
  scope: rg
  params: {
    aiProjectName: aiProject.outputs.aiProjectName
    roleDefinitionId: AzureAiDeveloper
    principalId: apiUserAssignedIdentity.outputs.principalId
  }
}

// Azure API Management for API gateway
module apiManagement './app/apim.bicep' = {
  name: 'apiManagement'
  scope: rg
  params: {
    location: location
    tags: tags
    serviceName: !empty(apimServiceName) ? apimServiceName : '${abbrs.apiManagementService}${resourceToken}'
    functionAppUrl: 'https://${functionAppName}.azurewebsites.net'
    userAssignedIdentityId: apiUserAssignedIdentity.outputs.resourceId
    contentSafetyEndpoint: contentSafety.outputs.endpoint
    contentSafetyResourceId: contentSafety.outputs.contentSafetyId
  }
}

// ==================================
// Outputs
// ==================================

@description('Azure Storage Account name for staging guidelines storage.')
output AZURE_STORAGE_ACCOUNT string = storage.outputs.name

@description('Connection string for the Azure AI Project.')
output PROJECT_CONNECTION_STRING string = aiProject.outputs.projectConnectionString

@description('Endpoint for Azure OpenAI services.')
output AZURE_OPENAI_ENDPOINT string = openai.outputs.azureOpenAIServiceEndpoint

@description('Name of the deployed Azure Function App.')
output AZURE_FUNCTION_NAME string = api.outputs.SERVICE_API_NAME

@description('Connection string for the Azure Storage Account.')
output AZUREWEBJOBSSTORAGE string = storage.outputs.primaryBlobEndpoint

@description('API Management service URL for accessing the cancer staging API.')
output APIM_SERVICE_URL string = apiManagement.outputs.serviceUrl

@description('API Management portal URL for API documentation and testing.')
output APIM_PORTAL_URL string = apiManagement.outputs.portalUrl

@description('Staging guidelines container name.')
output STAGING_CONTAINER_NAME string = stagingContainerName

@description('Azure OpenAI service name for key retrieval.')
output AZURE_OPENAI_SERVICE_NAME string = openai.outputs.aiServicesName

@description('Bing Search service name.')
output BING_SEARCH_SERVICE_NAME string = enableBingSearch ? bingSearch.outputs.searchServiceName : 'Not deployed'

@description('Bing Search endpoint.')
output BING_SEARCH_ENDPOINT string = enableBingSearch ? bingSearch.outputs.searchEndpoint : 'https://api.bing.microsoft.com/v7.0/search'

@description('Cosmos DB endpoint for cancer staging data storage.')
output COSMOS_ENDPOINT string = cosmosDb.outputs.documentEndpoint

@description('Cancer staging database name.')
output COSMOS_DATABASE_NAME string = stagingDatabaseName

@description('Cancer staging container name.')
output COSMOS_CONTAINER_NAME string = stagingContainerNameCosmos

@description('Content Safety service endpoint.')
output CONTENT_SAFETY_ENDPOINT string = contentSafety.outputs.endpoint
