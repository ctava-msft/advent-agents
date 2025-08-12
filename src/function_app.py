# =============================================================================
# CANCER STAGING AGENT WITH MCP PROTOCOL SUPPORT
# =============================================================================
#
# This application provides a cancer staging agent tool built with:
#
# 1. Azure Functions - Serverless compute for cancer staging analysis
#    - HTTP triggers - Standard RESTful API endpoints accessible over HTTP
#    - MCP triggers - Model Context Protocol for AI agent integration (e.g., GitHub Copilot)
#
# 2. Bing Search API - Web search for cancer staging information
#    - Searches medical literature and guidelines
#    - Provides up-to-date staging information
#
# 3. Azure Blob Storage - Storage for staging guidelines and documents
#    - Stores AJCC staging guidelines PDF
#    - Caches parsed guideline content
#
# 4. Azure OpenAI - Provides AI models for staging analysis
#    - Analyzes cancer staging information
#    - Uses GPT-4 for intelligent staging recommendations
#
# 5. Azure API Management - Secure API gateway
#    - Rate limiting, authentication, and monitoring
#    - Centralizes API management and security policies

import json
import logging
import os
import re
import uuid
import asyncio
from typing import Dict, Any, List, Optional
from datetime import datetime
import requests
import io

import azure.functions as func
from azure.cosmos.aio import CosmosClient
from azure.cosmos import PartitionKey, exceptions
from azure.storage.blob.aio import BlobServiceClient
from azure.identity.aio import DefaultAzureCredential
from azure.ai.inference.aio import ChatCompletionsClient
from azure.core.credentials import AzureKeyCredential
import PyPDF2

# Initialize the Azure Functions app
app = func.FunctionApp()

# Configure logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
logger = logging.getLogger(__name__)

# =============================================================================
# CONSTANTS AND CONFIGURATION
# =============================================================================

# Environment variables for Azure services
BING_SEARCH_KEY_ENV = "BING_SEARCH_KEY"
BING_SEARCH_ENDPOINT_ENV = "BING_SEARCH_ENDPOINT"
AZURE_STORAGE_ACCOUNT_ENV = "AZURE_STORAGE_ACCOUNT"
STAGING_CONTAINER_NAME_ENV = "STAGING_CONTAINER_NAME"
AZURE_OPENAI_ENDPOINT_ENV = "AZURE_OPENAI_ENDPOINT"
OPENAI_MODEL_NAME_ENV = "OPENAI_MODEL_NAME"
COSMOS_ENDPOINT_ENV = "COSMOS_ENDPOINT"
COSMOS_DATABASE_NAME_ENV = "COSMOS_DATABASE_NAME"
COSMOS_CONTAINER_NAME_ENV = "COSMOS_CONTAINER_NAME"

# Default values
DEFAULT_STAGING_CONTAINER = "staging-guidelines"
DEFAULT_COSMOS_DATABASE = "cancer-staging"
DEFAULT_COSMOS_CONTAINER = "staging-records"
AJCC_GUIDELINES_URL = "https://www.facs.org/media/2zvlrdmi/ajcc_staging_rules_8th_ed.pdf"
AJCC_GUIDELINES_BLOB_NAME = "ajcc_staging_rules_8th_ed.pdf"

# =============================================================================
# UTILITY CLASSES FOR MCP TOOL DEFINITIONS
# =============================================================================

class ToolProperty:
    """
    Defines a property for an MCP tool, including its name, data type, and description.
    """
    def __init__(self, property_name: str, property_type: str, description: str):
        self.propertyName = property_name
        self.propertyType = property_type
        self.description = description
        
    def to_dict(self):
        """Converts the property definition to a dictionary format for JSON serialization."""
        return {
            "propertyName": self.propertyName,
            "propertyType": self.propertyType,
            "description": self.description,
        }

# =============================================================================
# CANCER STAGING PROCESSOR CLASS
# =============================================================================

class CancerStagingProcessor:
    """
    Processes cancer staging queries using Bing Search, AJCC guidelines, and Azure OpenAI.
    """
    
    def __init__(self):
        """Initialize the processor with Azure service connections."""
        self.blob_client = None
        self.cosmos_client = None
        self.database = None
        self.container = None
        self.openai_client = None
        self.bing_search_key = None
        self.bing_search_endpoint = None
        self.ajcc_guidelines_content = None
        self.bing_search_available = False
        asyncio.create_task(self._setup_clients())
    
    async def _setup_clients(self):
        """Set up all required clients and connections."""
        try:
            # Setup Bing Search - try both environment variable names for backward compatibility
            self.bing_search_key = os.getenv(BING_SEARCH_KEY_ENV) or os.getenv("BING_SEARCH_KEY")
            self.bing_search_endpoint = os.getenv(BING_SEARCH_ENDPOINT_ENV, "https://api.bing.microsoft.com/v7.0/search")
            
            if self.bing_search_key and self.bing_search_key != '':
                self.bing_search_available = True
                logger.info("Bing Search API configured and available")
            else:
                self.bing_search_available = False
                logger.warning("Bing Search API not configured - continuing with offline analysis only")
                logger.info("Application will use AJCC guidelines and OpenAI analysis without web search")
            
            # Setup Cosmos DB
            cosmos_endpoint = os.getenv(COSMOS_ENDPOINT_ENV)
            if cosmos_endpoint:
                credential = DefaultAzureCredential()
                self.cosmos_client = CosmosClient(cosmos_endpoint, credential=credential)
                
                database_name = os.getenv(COSMOS_DATABASE_NAME_ENV, DEFAULT_COSMOS_DATABASE)
                container_name = os.getenv(COSMOS_CONTAINER_NAME_ENV, DEFAULT_COSMOS_CONTAINER)
                
                self.database = self.cosmos_client.get_database_client(database_name)
                self.container = self.database.get_container_client(container_name)
            
            # Setup Blob Storage
            storage_account = os.getenv(AZURE_STORAGE_ACCOUNT_ENV)
            if storage_account:
                credential = DefaultAzureCredential()
                self.blob_client = BlobServiceClient(
                    account_url=f"https://{storage_account}.blob.core.windows.net",
                    credential=credential
                )
            
            # Setup Azure OpenAI
            endpoint = os.getenv(AZURE_OPENAI_ENDPOINT_ENV)
            if endpoint:
                credential = DefaultAzureCredential()
                self.openai_client = ChatCompletionsClient(endpoint=endpoint, credential=credential)
            
            logger.info("Successfully initialized cancer staging processor")
            
        except Exception as e:
            logger.error(f"Error setting up cancer staging processor: {e}")
            # Don't raise the exception - allow the app to start without Bing Search
            logger.info("Cancer staging processor initialized with limited functionality")
    
    async def search_cancer_staging_info(self, query: str, count: int = 5) -> List[Dict[str, Any]]:
        """
        Search for cancer staging information using Bing Search API.
        
        Args:
            query: Search query for cancer staging information
            count: Number of search results to return
            
        Returns:
            List of search results with staging information
        """
        try:
            if not self.bing_search_available:
                logger.info("Bing Search not available - returning empty search results")
                return []
            
            # Enhanced query with medical and staging specific terms
            enhanced_query = f"cancer staging {query} AJCC TNM oncology medical"
            
            headers = {
                'Ocp-Apim-Subscription-Key': self.bing_search_key,
                'Content-Type': 'application/json'
            }
            
            params = {
                'q': enhanced_query,
                'count': count,
                'offset': 0,
                'mkt': 'en-US',
                'safesearch': 'Strict',
                'textDecorations': True,
                'textFormat': 'HTML'
            }
            
            response = requests.get(self.bing_search_endpoint, headers=headers, params=params, timeout=10)
            response.raise_for_status()
            
            search_results = response.json()
            
            results = []
            if 'webPages' in search_results and 'value' in search_results['webPages']:
                for item in search_results['webPages']['value']:
                    results.append({
                        'title': item.get('name', ''),
                        'url': item.get('url', ''),
                        'snippet': item.get('snippet', ''),
                        'date_last_crawled': item.get('dateLastCrawled', '')
                    })
            
            logger.info(f"Found {len(results)} search results for query: {query}")
            return results
            
        except Exception as e:
            logger.warning(f"Error searching for cancer staging info: {e}")
            logger.info("Continuing without web search results")
            return []
    
    async def download_and_parse_ajcc_guidelines(self) -> str:
        """
        Download and parse AJCC staging guidelines PDF.
        
        Returns:
            Parsed text content from the AJCC guidelines
        """
        try:
            if not self.blob_client:
                logger.warning("Blob client not initialized, skipping AJCC guidelines download")
                return ""
            
            container_name = os.getenv(STAGING_CONTAINER_NAME_ENV, DEFAULT_STAGING_CONTAINER)
            
            # Check if guidelines are already cached in blob storage
            try:
                blob_client = self.blob_client.get_blob_client(
                    container=container_name, 
                    blob=f"{AJCC_GUIDELINES_BLOB_NAME}.txt"
                )
                
                async with blob_client:
                    blob_data = await blob_client.download_blob()
                    content = await blob_data.readall()
                    logger.info("Retrieved cached AJCC guidelines from blob storage")
                    return content.decode('utf-8')
                    
            except Exception:
                # Guidelines not cached, download and parse
                logger.info("AJCC guidelines not cached, downloading and parsing...")
                
                # Download PDF
                response = requests.get(AJCC_GUIDELINES_URL)
                response.raise_for_status()
                
                # Parse PDF
                pdf_reader = PyPDF2.PdfReader(io.BytesIO(response.content))
                text_content = ""
                
                for page in pdf_reader.pages[:50]:  # Limit to first 50 pages
                    text_content += page.extract_text() + "\n"
                
                # Cache parsed content
                blob_client = self.blob_client.get_blob_client(
                    container=container_name,
                    blob=f"{AJCC_GUIDELINES_BLOB_NAME}.txt"
                )
                
                async with blob_client:
                    await blob_client.upload_blob(
                        text_content.encode('utf-8'),
                        overwrite=True
                    )
                
                logger.info("Successfully downloaded and cached AJCC guidelines")
                return text_content
                
        except Exception as e:
            logger.error(f"Error downloading/parsing AJCC guidelines: {e}")
            return ""
    
    async def store_staging_result(self, cancer_type: str, patient_info: str, staging_analysis: str, search_results: List[Dict[str, Any]]) -> Dict[str, Any]:
        """
        Store cancer staging result in Cosmos DB.
        
        Args:
            cancer_type: Type of cancer
            patient_info: Patient clinical information
            staging_analysis: AI-generated staging analysis
            search_results: Medical literature search results
            
        Returns:
            Stored document information
        """
        try:
            if not self.container:
                logger.warning("Cosmos DB not initialized, skipping result storage")
                return {"stored": False, "reason": "Cosmos DB not available"}
            
            # Create document for storage
            document = {
                "id": str(uuid.uuid4()),
                "cancer_type": cancer_type.lower(),
                "patient_info": patient_info,
                "staging_analysis": staging_analysis,
                "search_results": search_results[:5],  # Store top 5 search results
                "guidelines_used": "AJCC 8th Edition",
                "timestamp": datetime.utcnow().isoformat(),
                "version": "1.0"
            }
            
            # Store in Cosmos DB
            result = await self.container.create_item(document)
            
            logger.info(f"Successfully stored staging result with id: {result['id']}")
            return {
                "stored": True,
                "document_id": result['id'],
                "timestamp": result['timestamp']
            }
            
        except Exception as e:
            logger.error(f"Error storing staging result: {e}")
            return {"stored": False, "error": str(e)}
    
    async def get_staging_history(self, cancer_type: str, limit: int = 10) -> List[Dict[str, Any]]:
        """
        Get staging history for a specific cancer type.
        
        Args:
            cancer_type: Type of cancer to search for
            limit: Maximum number of records to return
            
        Returns:
            List of historical staging records
        """
        try:
            if not self.container:
                logger.warning("Cosmos DB not initialized, cannot retrieve history")
                return []
            
            query = f"SELECT TOP {limit} * FROM c WHERE c.cancer_type = @cancer_type ORDER BY c.timestamp DESC"
            parameters = [{"name": "@cancer_type", "value": cancer_type.lower()}]
            
            items = []
            async for item in self.container.query_items(
                query=query,
                parameters=parameters,
                enable_cross_partition_query=True
            ):
                # Remove sensitive patient info for history view
                history_item = {
                    "id": item["id"],
                    "cancer_type": item["cancer_type"],
                    "staging_summary": item["staging_analysis"][:200] + "..." if len(item["staging_analysis"]) > 200 else item["staging_analysis"],
                    "timestamp": item["timestamp"],
                    "guidelines_used": item.get("guidelines_used", "AJCC 8th Edition")
                }
                items.append(history_item)
            
            logger.info(f"Retrieved {len(items)} staging history records for {cancer_type}")
            return items
            
        except Exception as e:
            logger.error(f"Error retrieving staging history: {e}")
            return []

    async def analyze_cancer_staging(self, cancer_type: str, patient_info: str) -> Dict[str, Any]:
        """
        Analyze cancer staging based on patient information and guidelines.
        
        Args:
            cancer_type: Type of cancer (e.g., "breast cancer", "lung cancer")
            patient_info: Patient information and clinical findings
            
        Returns:
            Cancer staging analysis and recommendations
        """
        try:
            if not self.openai_client:
                raise ValueError("OpenAI client not initialized")
            
            # Get AJCC guidelines content
            if not self.ajcc_guidelines_content:
                self.ajcc_guidelines_content = await self.download_and_parse_ajcc_guidelines()
            
            # Search for additional staging information (optional)
            search_results = []
            if self.bing_search_available:
                try:
                    search_results = await self.search_cancer_staging_info(f"{cancer_type} staging TNM")
                except Exception as e:
                    logger.warning(f"Search failed, continuing without web results: {e}")
            
            # Prepare context for AI analysis
            context = f"""
            Cancer Type: {cancer_type}
            Patient Information: {patient_info}
            
            AJCC Guidelines (excerpt):
            {self.ajcc_guidelines_content[:5000] if self.ajcc_guidelines_content else "AJCC guidelines not available"}
            """
            
            if search_results:
                context += "\n\nRecent Medical Literature:\n"
                for i, result in enumerate(search_results[:3]):
                    context += f"\n{i+1}. {result['title']}: {result['snippet']}"
            else:
                context += "\n\nNote: Analysis based on AJCC guidelines and clinical expertise without current literature search."
            
            system_message = """You are an expert oncologist specializing in cancer staging using AJCC guidelines.
            
            Based on the provided patient information, AJCC guidelines, and any available medical literature:
            1. Analyze the cancer staging using TNM classification
            2. Provide stage grouping (Stage 0, I, II, III, IV)
            3. Explain the rationale for the staging
            4. Suggest additional diagnostic tests if needed
            5. Include relevant treatment considerations
            
            Always reference AJCC 8th edition guidelines and provide evidence-based recommendations.
            If information is insufficient for definitive staging, clearly state what additional information is needed.
            If current medical literature is not available, base recommendations on established AJCC guidelines."""
            
            response = await self.openai_client.complete(
                messages=[
                    {"role": "system", "content": system_message},
                    {"role": "user", "content": context}
                ],
                model=os.getenv(OPENAI_MODEL_NAME_ENV, "gpt-4o"),
                max_tokens=1500,
                temperature=0.1
            )
            
            staging_analysis = response.choices[0].message.content.strip()
            
            # Store the result in Cosmos DB
            storage_result = await self.store_staging_result(
                cancer_type, patient_info, staging_analysis, search_results
            )
            
            return {
                "cancer_type": cancer_type,
                "patient_info": patient_info,
                "staging_analysis": staging_analysis,
                "search_results": search_results,
                "search_available": self.bing_search_available,
                "guidelines_used": "AJCC 8th Edition",
                "storage_info": storage_result,
                "success": True,
                "timestamp": datetime.utcnow().isoformat()
            }
            
        except Exception as e:
            logger.error(f"Error analyzing cancer staging: {e}")
            return {
                "cancer_type": cancer_type,
                "patient_info": patient_info,
                "staging_analysis": None,
                "search_available": self.bing_search_available,
                "success": False,
                "error": str(e),
                "timestamp": datetime.utcnow().isoformat()
            }

# Initialize global processor instance
processor = CancerStagingProcessor()

# =============================================================================
# MCP TOOL PROPERTY DEFINITIONS
# =============================================================================

# Properties for the cancer_staging tool
tool_properties_cancer_staging = [
    ToolProperty("cancer_type", "string", "The type of cancer to analyze (e.g., 'breast cancer', 'lung cancer', 'prostate cancer')"),
    ToolProperty("patient_info", "string", "Patient clinical information including tumor characteristics, lymph node status, metastasis findings, and any relevant diagnostic results"),
]

# Convert tool properties to JSON for MCP tool registration
tool_properties_cancer_staging_json = json.dumps([prop.to_dict() for prop in tool_properties_cancer_staging])

# =============================================================================
# CANCER STAGING FUNCTIONALITY
# =============================================================================

# HTTP endpoint for cancer staging analysis
@app.route(route="cancer-staging", methods=["POST"], auth_level=func.AuthLevel.FUNCTION)
async def http_cancer_staging(req: func.HttpRequest) -> func.HttpResponse:
    """
    HTTP trigger function to analyze cancer staging based on patient information.
    
    Expects JSON payload:
    {
        "cancer_type": "type of cancer",
        "patient_info": "clinical findings and patient information"
    }
    """
    try:
        logger.info("Processing cancer staging request")
        
        req_body = req.get_json()
        if not req_body:
            return func.HttpResponse(
                json.dumps({"error": "Missing request body"}),
                status_code=400,
                headers={"Content-Type": "application/json"}
            )
        
        cancer_type = req_body.get("cancer_type", "").strip()
        patient_info = req_body.get("patient_info", "").strip()
        
        if not cancer_type or not patient_info:
            return func.HttpResponse(
                json.dumps({"error": "Both 'cancer_type' and 'patient_info' fields are required"}),
                status_code=400,
                headers={"Content-Type": "application/json"}
            )
        
        # Analyze cancer staging
        result = await processor.analyze_cancer_staging(cancer_type, patient_info)
        
        logger.info(f"Cancer staging analysis completed: success={result['success']}")
        
        return func.HttpResponse(
            json.dumps(result, default=str),
            status_code=200 if result["success"] else 500,
            headers={"Content-Type": "application/json"}
        )
        
    except Exception as e:
        logger.error(f"Error in http_cancer_staging: {e}", exc_info=True)
        return func.HttpResponse(
            json.dumps({
                "error": f"Internal server error: {str(e)}",
                "success": False,
                "timestamp": datetime.utcnow().isoformat()
            }),
            status_code=500,
            headers={"Content-Type": "application/json"}
        )

# MCP tool for cancer staging analysis
@app.generic_trigger(
    arg_name="req", 
    type="mcpToolTrigger",
    toolName="cancer_staging",
    description="Analyze cancer staging using AJCC guidelines and current medical literature. Provides TNM classification, stage grouping, and treatment considerations based on patient clinical information.",
    toolProperties=tool_properties_cancer_staging_json
)
async def mcp_cancer_staging(req: str) -> str:
    """
    MCP tool trigger for cancer staging analysis.
    
    This tool can be directly invoked by AI assistants (like GitHub Copilot) 
    via the Model Context Protocol to analyze cancer staging.
    """
    try:
        logger.info("Processing MCP cancer staging request")
        
        req_data = json.loads(req)
        args = req_data.get("arguments", {})
        cancer_type = args.get("cancer_type", "").strip()
        patient_info = args.get("patient_info", "").strip()
        
        if not cancer_type or not patient_info:
            return json.dumps({
                "error": "Both 'cancer_type' and 'patient_info' parameters are required",
                "success": False
            })
        
        # Analyze cancer staging
        result = await processor.analyze_cancer_staging(cancer_type, patient_info)
        
        # Format results for MCP response
        if result["success"]:
            summary = f"Cancer Staging Analysis for {result['cancer_type']}\n"
            summary += f"Analysis: {result['staging_analysis']}\n\n"
            summary += f"Guidelines: {result.get('guidelines_used', 'AJCC 8th Edition')}\n"
            
            if result.get('search_results'):
                summary += "\nRelevant Medical Literature:\n"
                for i, source in enumerate(result['search_results'][:3]):
                    summary += f"{i+1}. {source['title']}\n"
            
            result["summary"] = summary
        
        logger.info(f"MCP cancer staging analysis completed: success={result['success']}")
        return json.dumps(result, default=str)
        
    except Exception as e:
        logger.error(f"Error in mcp_cancer_staging: {e}", exc_info=True)
        return json.dumps({
            "error": f"Error processing cancer staging analysis: {str(e)}",
            "success": False,
            "timestamp": datetime.utcnow().isoformat()
        })

# =============================================================================
# SEARCH ENDPOINTS
# =============================================================================

# HTTP endpoint for searching cancer staging information
@app.route(route="search-staging", methods=["GET"], auth_level=func.AuthLevel.FUNCTION)
async def http_search_staging(req: func.HttpRequest) -> func.HttpResponse:
    """HTTP trigger function to search for cancer staging information."""
    try:
        logger.info("Processing staging search request")
        
        query = req.params.get('query', '').strip()
        count = min(int(req.params.get('count', '5')), 20)
        
        if not query:
            return func.HttpResponse(
                json.dumps({"error": "Query parameter is required"}),
                status_code=400,
                headers={"Content-Type": "application/json"}
            )
        
        # Search for staging information
        search_results = await processor.search_cancer_staging_info(query, count)
        
        result = {
            "query": query,
            "results": search_results,
            "count": len(search_results),
            "success": True,
            "timestamp": datetime.utcnow().isoformat()
        }
        
        logger.info(f"Search completed: {len(search_results)} results found")
        
        return func.HttpResponse(
            json.dumps(result, default=str),
            status_code=200,
            headers={"Content-Type": "application/json"}
        )
        
    except Exception as e:
        logger.error(f"Error in http_search_staging: {e}", exc_info=True)
        return func.HttpResponse(
            json.dumps({
                "error": f"Internal server error: {str(e)}",
                "success": False,
                "timestamp": datetime.utcnow().isoformat()
            }),
            status_code=500,
            headers={"Content-Type": "application/json"}
        )

# HTTP endpoint for staging history
@app.route(route="staging-history", methods=["GET"], auth_level=func.AuthLevel.FUNCTION)
async def http_staging_history(req: func.HttpRequest) -> func.HttpResponse:
    """HTTP trigger function to get staging history for a specific cancer type."""
    try:
        logger.info("Processing staging history request")
        
        cancer_type = req.params.get('cancer_type', '').strip()
        limit = min(int(req.params.get('limit', '10')), 50)
        
        if not cancer_type:
            return func.HttpResponse(
                json.dumps({"error": "cancer_type parameter is required"}),
                status_code=400,
                headers={"Content-Type": "application/json"}
            )
        
        # Get staging history
        history_records = await processor.get_staging_history(cancer_type, limit)
        
        result = {
            "cancer_type": cancer_type,
            "history": history_records,
            "count": len(history_records),
            "limit": limit,
            "success": True,
            "timestamp": datetime.utcnow().isoformat()
        }
        
        logger.info(f"Staging history retrieved: {len(history_records)} records for {cancer_type}")
        
        return func.HttpResponse(
            json.dumps(result, default=str),
            status_code=200,
            headers={"Content-Type": "application/json"}
        )
        
    except Exception as e:
        logger.error(f"Error in http_staging_history: {e}", exc_info=True)
        return func.HttpResponse(
            json.dumps({
                "error": f"Internal server error: {str(e)}",
                "success": False,
                "timestamp": datetime.utcnow().isoformat()
            }),
            status_code=500,
            headers={"Content-Type": "application/json"}
        )

# Health check endpoint
@app.route(route="health", methods=["GET"], auth_level=func.AuthLevel.ANONYMOUS)
async def http_health_check(req: func.HttpRequest) -> func.HttpResponse:
    """Health check endpoint for monitoring and load balancing."""
    try:
        logger.info("Processing health check")
        
        # Test Bing Search
        bing_status = "healthy" if processor.bing_search_key else "unhealthy: missing key"
        
        # Test OpenAI connection
        openai_status = "healthy" if processor.openai_client else "unhealthy: not initialized"
        
        # Test Blob Storage
        blob_status = "healthy" if processor.blob_client else "unhealthy: not initialized"
        
        # Test Cosmos DB
        cosmos_status = "healthy" if processor.container else "unhealthy: not initialized"
        
        overall_status = "healthy" if all(
            status == "healthy" for status in [bing_status, openai_status, blob_status, cosmos_status]
        ) else "degraded"
        
        health_status = {
            "status": overall_status,
            "bing_search": bing_status,
            "azure_openai": openai_status,
            "blob_storage": blob_status,
            "cosmos_db": cosmos_status,
            "timestamp": datetime.utcnow().isoformat(),
            "service": "cancer-staging-agent"
        }
        
        logger.info(f"Health check completed: {health_status['status']}")
        
        return func.HttpResponse(
            json.dumps(health_status),
            status_code=200,
            headers={"Content-Type": "application/json"}
        )
        
    except Exception as e:
        logger.error(f"Error in health check: {e}", exc_info=True)
        return func.HttpResponse(
            json.dumps({
                "status": "unhealthy",
                "error": str(e),
                "timestamp": datetime.utcnow().isoformat()
            }),
            status_code=500,
            headers={"Content-Type": "application/json"}
        )

# =============================================================================
# INITIALIZE STAGING GUIDELINES ON STARTUP
# =============================================================================

@app.function_name("initialize_staging_guidelines")
@app.timer_trigger(schedule="0 0 0 1 1 *", arg_name="timer", run_on_startup=True)
async def initialize_staging_guidelines(timer: func.TimerRequest) -> None:
    """Initialize AJCC staging guidelines on function app startup."""
    try:
        logger.info("Initializing AJCC staging guidelines")
        
        # Download and cache AJCC guidelines
        await processor.download_and_parse_ajcc_guidelines()
        
        logger.info("AJCC staging guidelines initialization completed")
        
    except Exception as e:
        logger.error(f"Error initializing staging guidelines: {e}", exc_info=True)