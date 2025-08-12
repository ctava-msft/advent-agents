<!--
---
name: Cancer Staging Agent with MCP Tools
description: A serverless cancer staging analysis service using Azure Functions, Azure OpenAI, Bing Search, and API Management with AJCC guidelines integration.
page_type: sample
languages:
- python
- bicep
- azdeveloper
products:
- azure-functions
- azure-openai
- azure-cognitive-search
- azure-api-management
- azure-ai-services
- azure-storage
urlFragment: cancer-staging-agent
---
-->

<p align="center">
  <b>Cancer Staging Agent · Intelligent Cancer Staging Analysis with MCP Tools</b>
</p>

![Healthcare Overview](hco.jpg)

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://github.com/codespaces/new?hide_repo_select=true&ref=main&repo=ctava-msft/ct-medimageinsights&machine=basicLinux32gb&devcontainer_path=.devcontainer%2Fdevcontainer.json)
[![Open in Dev Containers](https://img.shields.io/static/v1?style=for-the-badge&label=Dev%20Containers&message=Open&color=blue&logo=visualstudiocode)](https://vscode.dev/redirect?url=vscode://ms-vscode-remote.remote-containers/cloneInVolume?url=https://github.com/ctava-msft/ct-medimageinsights)

Cancer Staging Agent is an **Azure Functions**–based reference application that provides intelligent cancer staging analysis using AJCC guidelines and current medical literature. The service exposes functionality through **MCP (Model Context Protocol) tools** consumable by GitHub Copilot Chat and other MCP‑aware clients, and provides a secure API gateway through **Azure API Management**.

## Key Highlights

- **APIM fronts all API calls** – Azure API Management serves as the central gateway for all API communications
- **Content Safety integrated into APIM using a policy** – Built-in content filtering and safety checks at the API gateway level
- **APIM acts as an Agent Registry using MCP protocol** – Model Context Protocol (MCP) enables dynamic agent discovery and registration
- **Cancer Staging Use Case is operational and registered in APIM using MCP** – Live healthcare use case demonstrating AI-powered cancer staging workflows

* **AJCC Guidelines Integration** – uses AJCC 8th Edition staging guidelines for accurate cancer staging
* **Medical Literature Search** – searches current medical literature using **Bing Search API**
* **AI-Powered Analysis** – leverages **Azure OpenAI GPT-4** for intelligent staging recommendations
* **TNM Classification** – provides detailed TNM staging and stage grouping analysis
* **Secure API Gateway** – exposes endpoints through **Azure API Management** with rate limiting and authentication
* **MCP Protocol Support** – integrates with GitHub Copilot and other AI assistants as interactive tools
* **Healthcare Compliance** – designed with security best practices for medical data handling

The project ships with reproducible **azd** infrastructure, so `azd up` will stand up the entire stack – Functions, Blob Storage, Azure OpenAI, Bing Search, and API Management – in a single command.

## Features

* **Cancer Staging Analysis** – comprehensive staging using AJCC 8th Edition guidelines
* **TNM Classification** – detailed tumor, node, metastasis classification
* **Medical Literature Search** – access to current oncology research and guidelines
* **Treatment Recommendations** – staging-based treatment considerations
* **Multiple Cancer Types** – support for breast, lung, prostate, colorectal, and other cancers
* **Secure API Gateway** – Azure API Management with rate limiting and authentication
* **MCP Protocol Support** – integrate with GitHub Copilot and other AI assistants
* **AJCC Guidelines PDF** – automatic download and parsing of official staging guidelines
* **Comprehensive Logging** – Application Insights integration with detailed diagnostics

### API Endpoints

| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/api/cancer-staging` | POST | Analyze cancer staging based on patient clinical information |
| `/api/search-staging` | GET | Search for cancer staging information in medical literature |
| `/api/health` | GET | Health check endpoint |

### MCP Tools

| Tool Name | Purpose |
|-----------|---------|
| `cancer_staging` | Analyze cancer staging using AJCC guidelines and medical literature |

## AJCC Guidelines Reference

This application uses the **AJCC Cancer Staging Manual, 8th Edition** as the primary reference for cancer staging:

**Official Guidelines PDF**: [AJCC Staging Rules 8th Edition](https://www.facs.org/media/2zvlrdmi/ajcc_staging_rules_8th_ed.pdf)

### Key Features of AJCC 8th Edition:
- **TNM Classification System** - Standardized tumor (T), node (N), metastasis (M) staging
- **Stage Grouping** - Conversion of TNM categories to overall stage (0, I, II, III, IV)
- **Site-Specific Guidelines** - Detailed staging criteria for different cancer types
- **Prognostic Factors** - Integration of molecular markers and biomarkers
- **Updated Classifications** - Revised staging for multiple cancer sites

The application automatically downloads and parses these guidelines to provide evidence-based staging recommendations.

## Getting Started

### Prerequisites

* Azure subscription with appropriate permissions
* Azure CLI (`az`) installed
* Azure Developer CLI (`azd`) installed
* Python 3.11+ for local development

### Quick Deployment

```bash
# Clone the repository
git clone <repository-url>
cd cancer-staging-agent

# Login to Azure
azd auth login

# Deploy everything
azd up
```

The deployment will:
1. Create all Azure resources (Functions, Blob Storage, OpenAI, Bing Search, API Management)
2. Deploy the function app code
3. Configure API Management with proper endpoints
4. Download and cache AJCC staging guidelines automatically

### Local Development

```bash
# Install dependencies
pip install -r src/requirements.txt

# Generate local settings from deployed resources
./scripts/generate-settings.sh

# Run locally
cd src
func start
```

## Usage Examples

### Via HTTP API

```bash
# Analyze breast cancer staging
curl -X POST "https://your-function-app.azurewebsites.net/api/cancer-staging" \
  -H "Content-Type: application/json" \
  -d '{
    "cancer_type": "breast cancer",
    "patient_info": "55-year-old female with invasive ductal carcinoma. Tumor size 3.2 cm, grade 2, ER/PR positive, HER2 negative. One positive lymph node detected. No distant metastases on imaging."
  }'

# Search for staging information
curl "https://your-function-app.azurewebsites.net/api/search-staging?query=lung cancer TNM staging&count=5"

# Health check
curl "https://your-function-app.azurewebsites.net/api/health"
```

### Via API Management

```bash
# Staging analysis through APIM gateway
curl -X POST "https://your-apim.azure-api.net/cancer/cancer-staging" \
  -H "Content-Type: application/json" \
  -H "Ocp-Apim-Subscription-Key: YOUR-KEY" \
  -d '{
    "cancer_type": "lung cancer",
    "patient_info": "67-year-old male with NSCLC, T2N1M1 staging suspected based on imaging"
  }'
```

### Sample Staging Queries

- **Breast Cancer**: "55-year-old female with invasive ductal carcinoma, 3.2 cm tumor, one positive lymph node"
- **Lung Cancer**: "67-year-old male with NSCLC adenocarcinoma, 4.5 cm tumor with mediastinal nodes and liver mets"
- **Prostate Cancer**: "62-year-old male with PSA 15.2, Gleason 7 (3+4), palpable nodule confined to prostate"
- **Colorectal Cancer**: "58-year-old with sigmoid adenocarcinoma, T3N1M0 staging"

## Architecture

The solution uses a serverless architecture with these Azure services:

- **Azure Functions** - Serverless compute hosting the API endpoints
- **Azure Blob Storage** - Storage for AJCC guidelines and cached content
- **Azure OpenAI** - GPT-4 model for staging analysis and recommendations
- **Bing Search API** - Medical literature and staging information search
- **Azure API Management** - Secure API gateway with rate limiting
- **Application Insights** - Monitoring, logging, and diagnostics

## Cancer Staging Process

1. **Patient Information Input** - Clinical findings, diagnostic results, tumor characteristics
2. **AJCC Guidelines Reference** - Automatic lookup in cached AJCC 8th Edition guidelines
3. **Medical Literature Search** - Real-time search for current staging information
4. **AI Analysis** - GPT-4 analyzes all information using medical expertise
5. **TNM Classification** - Detailed T, N, M category assignment
6. **Stage Grouping** - Overall stage determination (0, I, II, III, IV)
7. **Treatment Recommendations** - Staging-based treatment considerations

## Supported Cancer Types

The agent supports staging analysis for all major cancer types including:

- **Breast Cancer** - Invasive and in situ carcinomas
- **Lung Cancer** - NSCLC and SCLC
- **Prostate Cancer** - Adenocarcinoma staging
- **Colorectal Cancer** - Colon and rectal carcinomas
- **Melanoma** - Cutaneous melanoma staging
- **Pancreatic Cancer** - Adenocarcinoma staging
- **Ovarian Cancer** - Epithelial ovarian tumors
- **Thyroid Cancer** - Papillary, follicular, and other types

## Security & Compliance

- **Managed Identity** authentication between all Azure services
- **HTTPS only** communication
- **API Management** gateway with subscription keys and rate limiting
- **Application Insights** for comprehensive monitoring and audit trails
- **Network isolation** ready (Private Endpoints can be enabled)
- **HIPAA-ready** architecture for healthcare data handling

### Required Azure Role Assignments

The managed identity requires these permissions:
* **Storage Blob Data Contributor** - for AJCC guidelines storage
* **Storage Queue Data Contributor** - for Azure Functions storage
* **Application Insights Monitoring Metrics Publisher** - for telemetry
* **Azure AI Project Developer** - for AI services access

### Azure Service Dependencies

* **Bing Search API** (Optional) - Provides medical literature search capabilities
  - If unavailable in your region, the application will function using only AJCC guidelines
  - Currently supported in global region only
* **Azure OpenAI** - Required for cancer staging analysis
* **Azure Blob Storage** - Required for AJCC guidelines storage
* **Azure Cosmos DB** - Required for staging history storage

## Monitoring & Diagnostics

The solution includes comprehensive monitoring:

- **Application Insights** integration for all functions
- **Structured logging** throughout the application
- **Health check endpoint** for service monitoring
- **Custom metrics** for staging analysis performance
- **Distributed tracing** for request correlation
- **Medical compliance logging** for audit requirements
- **Graceful degradation** when optional services are unavailable

## Resources

* **AJCC Guidelines** – [AJCC Cancer Staging Manual 8th Edition](https://www.facs.org/media/2zvlrdmi/ajcc_staging_rules_8th_ed.pdf)
* Blog – *Build AI agent tools using Remote MCP with Azure Functions* ([Tech Community](https://techcommunity.microsoft.com/blog/appsonazureblog/build-ai-agent-tools-using-remote-mcp-with-azure-functions/4401059))
* Model Context Protocol spec – [https://aka.ms/mcp](https://aka.ms/mcp)
* Azure Functions Remote MCP docs – [https://aka.ms/azure-functions-mcp](https://aka.ms/azure-functions-mcp)
* Develop Python apps for Azure AI – [https://learn.microsoft.com/azure/developer/python/azure-ai-for-python-developers](https://learn.microsoft.com/azure/developer/python/azure-ai-for-python-developers)

## Contributing

Standard **fork → branch → PR** workflow. Use *Conventional Commits* (`feat:`, `fix:`) in commit messages.

---

## License

MIT © Microsoft Corporation
