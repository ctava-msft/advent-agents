@description('Azure region of the deployment')
param location string

@description('Tags to add to the resources')
param tags object

@description('APIM service name')
param serviceName string

@description('Publisher email for APIM')
param publisherEmail string = 'admin@contoso.com'

@description('Publisher name for APIM')
param publisherName string = 'Medical Data API Publisher'

@description('Pricing tier of the APIM service')
@allowed(['Developer', 'Basic', 'Standard', 'Premium', 'Consumption'])
param sku string = 'Developer'

@description('The Azure Function App backend URL')
param functionAppUrl string

@description('User-assigned managed identity resource ID for APIM')
param userAssignedIdentityId string

@description('Content Safety service endpoint')
param contentSafetyEndpoint string

@description('Content Safety service resource ID for secure key retrieval')
param contentSafetyResourceId string

resource apimService 'Microsoft.ApiManagement/service@2023-05-01-preview' = {
  name: serviceName
  location: location
  tags: tags
  sku: {
    name: sku
    capacity: sku == 'Consumption' ? 0 : 1
  }
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${userAssignedIdentityId}': {}
    }
  }
  properties: {
    publisherEmail: publisherEmail
    publisherName: publisherName
    publicNetworkAccess: 'Enabled'
    virtualNetworkType: 'None'
    disableGateway: false
    developerPortalStatus: 'Enabled'
    customProperties: {
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Tls11': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Protocols.Tls10': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Backend.Protocols.Tls11': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Security.Backend.Protocols.Tls10': 'false'
      'Microsoft.WindowsAzure.ApiManagement.Gateway.Protocols.Server.Http2': 'true'
    }
  }
}

// API for Cancer Staging Service
resource cancerStagingApi 'Microsoft.ApiManagement/service/apis@2023-05-01-preview' = {
  parent: apimService
  name: 'cancer-staging-api'
  properties: {
    displayName: 'Cancer Staging Analysis API'
    description: 'API for cancer staging analysis using AJCC guidelines and medical literature search'
    serviceUrl: functionAppUrl
    path: 'cancer'
    protocols: ['https']
    subscriptionRequired: true
    apiVersion: 'v1'
    apiVersionSetId: cancerStagingApiVersionSet.id
    authenticationSettings: {
      oAuth2AuthenticationSettings: []
      openidAuthenticationSettings: []
    }
  }
}

resource cancerStagingApiVersionSet 'Microsoft.ApiManagement/service/apiVersionSets@2023-05-01-preview' = {
  parent: apimService
  name: 'cancer-staging-api-version-set'
  properties: {
    displayName: 'Cancer Staging API'
    description: 'Version set for Cancer Staging Analysis API'
    versioningScheme: 'Segment'
  }
}

// Operations for the Cancer Staging API
resource cancerStagingOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  parent: cancerStagingApi
  name: 'cancer-staging'
  properties: {
    displayName: 'Analyze Cancer Staging'
    method: 'POST'
    urlTemplate: '/cancer-staging'
    description: 'Analyze cancer staging using AJCC guidelines and medical literature'
    request: {
      queryParameters: []
      headers: []
      representations: [
        {
          contentType: 'application/json'
        }
      ]
    }
    responses: [
      {
        statusCode: 200
        description: 'Successful staging analysis'
        representations: [
          {
            contentType: 'application/json'
          }
        ]
      }
      {
        statusCode: 400
        description: 'Bad request'
      }
      {
        statusCode: 500
        description: 'Internal server error'
      }
    ]
  }
}

resource searchStagingOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  parent: cancerStagingApi
  name: 'search-staging'
  properties: {
    displayName: 'Search Staging Information'
    method: 'GET'
    urlTemplate: '/search-staging'
    description: 'Search for cancer staging information in medical literature'
    request: {
      queryParameters: [
        {
          name: 'query'
          type: 'string'
          description: 'Search query for staging information'
          required: true
        }
        {
          name: 'count'
          type: 'integer'
          description: 'Number of results to return (1-20, default: 5)'
          defaultValue: '5'
        }
      ]
      headers: []
    }
    responses: [
      {
        statusCode: 200
        description: 'Successful search results'
      }
      {
        statusCode: 400
        description: 'Bad request'
      }
      {
        statusCode: 500
        description: 'Internal server error'
      }
    ]
  }
}

resource stagingHistoryOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  parent: cancerStagingApi
  name: 'staging-history'
  properties: {
    displayName: 'Get Staging History'
    method: 'GET'
    urlTemplate: '/staging-history'
    description: 'Retrieve staging history for a specific cancer type'
    request: {
      queryParameters: [
        {
          name: 'cancer_type'
          type: 'string'
          description: 'Type of cancer to get history for'
          required: true
        }
        {
          name: 'limit'
          type: 'integer'
          description: 'Maximum number of records to return (1-50, default: 10)'
          defaultValue: '10'
        }
      ]
      headers: []
    }
    responses: [
      {
        statusCode: 200
        description: 'Successful history retrieval'
      }
      {
        statusCode: 400
        description: 'Bad request'
      }
      {
        statusCode: 500
        description: 'Internal server error'
      }
    ]
  }
}

resource cancerStagingHealthCheckOperation 'Microsoft.ApiManagement/service/apis/operations@2023-05-01-preview' = {
  parent: cancerStagingApi
  name: 'health-check'
  properties: {
    displayName: 'Health Check'
    method: 'GET'
    urlTemplate: '/health'
    description: 'Check the health status of the cancer staging service'
    responses: [
      {
        statusCode: 200
        description: 'Service is healthy'
      }
      {
        statusCode: 503
        description: 'Service is degraded or unhealthy'
      }
    ]
  }
}

// Products and subscriptions
resource cancerStagingProduct 'Microsoft.ApiManagement/service/products@2023-05-01-preview' = {
  parent: apimService
  name: 'cancer-staging-product'
  properties: {
    displayName: 'Cancer Staging API Product'
    description: 'Product for accessing cancer staging analysis services'
    subscriptionRequired: true
    approvalRequired: true
    state: 'published'
    subscriptionsLimit: 100
    terms: 'By using this API, you agree to comply with all applicable healthcare data regulations, privacy requirements, and use the staging information for educational and clinical decision support purposes only.'
  }
}

resource cancerStagingProductApiLink 'Microsoft.ApiManagement/service/products/apis@2023-05-01-preview' = {
  parent: cancerStagingProduct
  name: cancerStagingApi.name
}

resource cancerStagingApiPolicy 'Microsoft.ApiManagement/service/apis/policies@2023-05-01-preview' = {
  parent: cancerStagingApi
  name: 'policy'
  properties: {
    value: '''
      <policies>
        <inbound>
          <base />
          <rate-limit calls="50" renewal-period="60" />
          <rate-limit-by-key calls="5" renewal-period="60" counter-key="@(context.Request.IpAddress)" />
          
          <!-- Content Safety Check for Medical Content -->
          <choose>
            <when condition="@(context.Request.Method == &quot;POST&quot; &amp;&amp; context.Request.Body != null)">
              <set-variable name="requestBody" value="@(context.Request.Body.As&lt;JObject&gt;(preserveContent: true))" />
              <set-variable name="patientInfo" value="@{
                var body = (JObject)context.Variables[&quot;requestBody&quot;];
                return body[&quot;patient_info&quot;]?.ToString() ?? &quot;&quot;;
              }" />
              
              <!-- Only check content if patient_info is present and not empty -->
              <choose>
                <when condition="@(!string.IsNullOrEmpty((string)context.Variables[&quot;patientInfo&quot;]))">
                  <!-- Call Content Safety API -->
                  <send-request mode="new" response-variable-name="contentSafetyResponse" timeout="10" ignore-error="true">
                    <set-url>@("${contentSafetyEndpoint}" + "/contentsafety/text:analyze?api-version=2023-10-01")</set-url>
                    <set-method>POST</set-method>
                    <set-header name="Ocp-Apim-Subscription-Key" exists-action="override">
                      <value>{{ContentSafetyAPIKey}}</value>
                    </set-header>
                    <set-header name="Content-Type" exists-action="override">
                      <value>application/json</value>
                    </set-header>
                    <set-body>@{
                      var patientInfo = (string)context.Variables["patientInfo"];
                      return new JObject(
                        new JProperty("text", patientInfo),
                        new JProperty("categories", new JArray("Hate", "SelfHarm", "Sexual", "Violence")),
                        new JProperty("blocklistNames", new JArray()),
                        new JProperty("outputType", "FourSeverityLevels")
                      ).ToString();
                    }</set-body>
                  </send-request>
                  
                  <!-- Check Content Safety Response -->
                  <choose>
                    <when condition="@{
                      var response = (IResponse)context.Variables[&quot;contentSafetyResponse&quot;];
                      if (response != null &amp;&amp; response.StatusCode == 200) {
                        var result = response.Body.As&lt;JObject&gt;();
                        var categoriesResult = result[&quot;categoriesAnalysis&quot;];
                        if (categoriesResult != null) {
                          foreach (var category in categoriesResult) {
                            if ((int)category[&quot;severity&quot;] &gt;= 6) { 
                              return true;
                            }
                          }
                        }
                      }
                      return false;
                    }">
                      <return-response>
                        <set-status code="400" reason="Content Flagged" />
                        <set-header name="Content-Type" exists-action="override">
                          <value>application/json</value>
                        </set-header>
                        <set-body>{"error": "Content flagged by safety filters", "message": "The submitted content contains potentially harmful material. Please review and modify your request."}</set-body>
                      </return-response>
                    </when>
                  </choose>
                </when>
              </choose>
            </when>
          </choose>
          
          <cors allow-credentials="false">
            <allowed-origins>
              <origin>*</origin>
            </allowed-origins>
            <allowed-methods>
              <method>GET</method>
              <method>POST</method>
              <method>OPTIONS</method>
            </allowed-methods>
            <allowed-headers>
              <header>Content-Type</header>
              <header>Authorization</header>
            </allowed-headers>
          </cors>
          <set-header name="X-API-Version" exists-action="override">
            <value>v1</value>
          </set-header>
          <set-header name="X-Medical-Disclaimer" exists-action="override">
            <value>For educational and clinical decision support only. Not a substitute for professional medical judgment.</value>
          </set-header>
        </inbound>
        <backend>
          <base />
        </backend>
        <outbound>
          <base />
          <set-header name="X-Powered-By" exists-action="delete" />
          <set-header name="Server" exists-action="delete" />
          
          <!-- Content Safety Check for Response -->
          <choose>
            <when condition="@(context.Response.StatusCode == 200)">
              <set-variable name="responseBody" value="@(context.Response.Body.As&lt;JObject&gt;(preserveContent: true))" />
              <set-variable name="stagingAnalysis" value="@{
                var body = (JObject)context.Variables[&quot;responseBody&quot;];
                return body[&quot;staging_analysis&quot;]?.ToString() ?? &quot;&quot;;
              }" />
              
              <!-- Only check content if staging_analysis is present and not empty -->
              <choose>
                <when condition="@(!string.IsNullOrEmpty((string)context.Variables[&quot;stagingAnalysis&quot;]))">
                  <!-- Call Content Safety API for response -->
                  <send-request mode="new" response-variable-name="outputContentSafetyResponse" timeout="10" ignore-error="true">
                    <set-url>@("${contentSafetyEndpoint}" + "/contentsafety/text:analyze?api-version=2023-10-01")</set-url>
                    <set-method>POST</set-method>
                    <set-header name="Ocp-Apim-Subscription-Key" exists-action="override">
                      <value>{{ContentSafetyAPIKey}}</value>
                    </set-header>
                    <set-header name="Content-Type" exists-action="override">
                      <value>application/json</value>
                    </set-header>
                    <set-body>@{
                      var stagingAnalysis = (string)context.Variables["stagingAnalysis"];
                      return new JObject(
                        new JProperty("text", stagingAnalysis),
                        new JProperty("categories", new JArray("Hate", "SelfHarm", "Sexual", "Violence")),
                        new JProperty("outputType", "FourSeverityLevels")
                      ).ToString();
                    }</set-body>
                  </send-request>
                  
                  <!-- Filter response if content is flagged -->
                  <choose>
                    <when condition="@{
                      var response = (IResponse)context.Variables[&quot;outputContentSafetyResponse&quot;];
                      if (response != null &amp;&amp; response.StatusCode == 200) {
                        var result = response.Body.As&lt;JObject&gt;();
                        var categoriesResult = result[&quot;categoriesAnalysis&quot;];
                        if (categoriesResult != null) {
                          foreach (var category in categoriesResult) {
                            if ((int)category[&quot;severity&quot;] &gt;= 6) {
                              return true;
                            }
                          }
                        }
                      }
                      return false;
                    }">
                      <set-body>{"error": "Response content flagged", "message": "The generated response contains potentially harmful content and has been filtered."}</set-body>
                    </when>
                  </choose>
                </when>
              </choose>
            </when>
          </choose>
        </outbound>
        <on-error>
          <base />
        </on-error>
      </policies>
    '''
  }
}

// Named values for secure key storage
resource contentSafetyKeyNamedValue 'Microsoft.ApiManagement/service/namedValues@2023-05-01-preview' = {
  parent: apimService
  name: 'ContentSafetyAPIKey'
  properties: {
    displayName: 'ContentSafetyAPIKey'
    secret: true
    value: listKeys(contentSafetyResourceId, '2023-10-01-preview').key1
  }
}

output serviceName string = apimService.name
output serviceUrl string = 'https://${apimService.properties.gatewayUrl}'
output portalUrl string = apimService.properties.portalUrl != null ? apimService.properties.portalUrl : ''
output managementApiUrl string = apimService.properties.managementApiUrl
output resourceId string = apimService.id
output contentSafetyEndpoint string = contentSafetyEndpoint
