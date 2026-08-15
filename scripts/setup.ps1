param(
    [string]$SubscriptionId = "",
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ResourceGroup,
    [string]$Location = "australiaeast",
    [string]$NamePrefix = "ai200messagingdemo"
)

$ErrorActionPreference = "Stop"

function Invoke-AzCli {
    param([string[]]$Arguments)
    & az @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI command failed: az $($Arguments -join ' ')"
    }
}

Write-Host "=== AI-200 Event Grid + Service Bus Demo Setup ===" -ForegroundColor Cyan

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw "Azure CLI is required. Install it from https://learn.microsoft.com/cli/azure/install-azure-cli"
}

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw ".NET 8 SDK is required."
}

Write-Host "Checking Azure login..."
$accountJson = az account show 2>$null
if ($LASTEXITCODE -ne 0) {
    az login
}

if ($SubscriptionId) {
    Invoke-AzCli @("account", "set", "--subscription", $SubscriptionId)
}

$subscription = (az account show --query id -o tsv)
Write-Host "Using subscription: $subscription"

# Resource names must be globally unique for Storage and Function App.
$suffix = (Get-Random -Minimum 1000 -Maximum 9999)
$storageName = "$NamePrefix$($suffix)st"       # <= 24 chars recommended
$functionApp = "$NamePrefix$($suffix)func"
$serviceBusNs = "$NamePrefix$($suffix)sb"
$queueName = "document-processing"
$eventSubName = "blob-created-to-function"

Write-Host "Creating or updating resource group: $ResourceGroup"
Invoke-AzCli @(
    "group", "create",
    "--name", $ResourceGroup,
    "--location", $Location
)

Write-Host "Creating Storage Account: $storageName"
Invoke-AzCli @(
    "storage", "account", "create",
    "--name", $storageName,
    "--resource-group", $ResourceGroup,
    "--location", $Location,
    "--sku", "Standard_LRS",
    "--kind", "StorageV2"
)

$storageConnection = az storage account show-connection-string `
    --name $storageName `
    --resource-group $ResourceGroup `
    --query connectionString -o tsv

Write-Host "Creating blob container: documents"
Invoke-AzCli @(
    "storage", "container", "create",
    "--name", "documents",
    "--account-name", $storageName,
    "--connection-string", $storageConnection
)

Write-Host "Creating Service Bus namespace: $serviceBusNs"
Invoke-AzCli @(
    "servicebus", "namespace", "create",
    "--name", $serviceBusNs,
    "--resource-group", $ResourceGroup,
    "--location", $Location,
    "--sku", "Standard"
)

Write-Host "Creating Service Bus queue: $queueName"
Invoke-AzCli @(
    "servicebus", "queue", "create",
    "--name", $queueName,
    "--namespace-name", $serviceBusNs,
    "--resource-group", $ResourceGroup,
    "--max-delivery-count", "5"
)

$serviceBusConnection = az servicebus namespace authorization-rule keys list `
    --resource-group $ResourceGroup `
    --namespace-name $serviceBusNs `
    --name RootManageSharedAccessKey `
    --query primaryConnectionString -o tsv

Write-Host "Creating Function App: $functionApp"
Invoke-AzCli @(
    "functionapp", "create",
    "--resource-group", $ResourceGroup,
    "--name", $functionApp,
    "--storage-account", $storageName,
    "--consumption-plan-location", $Location,
    "--functions-version", "4",
    "--runtime", "dotnet-isolated",
    "--runtime-version", "8.0",
    "--os-type", "Windows"
)

Write-Host "Configuring Function App settings"
Invoke-AzCli @(
    "functionapp", "config", "appsettings", "set",
    "--resource-group", $ResourceGroup,
    "--name", $functionApp,
    "--settings",
    "FUNCTIONS_WORKER_RUNTIME=dotnet-isolated",
    "FUNCTIONS_EXTENSION_VERSION=~4",
    "ServiceBusConnection=$serviceBusConnection",
    "ServiceBusQueueName=$queueName",
    "AzureWebJobsStorage=$storageConnection"
)

Write-Host ""
Write-Host "=== Azure resources created ===" -ForegroundColor Green
Write-Host "Resource Group : $ResourceGroup"
Write-Host "Storage        : $storageName"
Write-Host "Container      : documents"
Write-Host "Service Bus    : $serviceBusNs"
Write-Host "Queue          : $queueName"
Write-Host "Function App   : $functionApp"
Write-Host ""

# Save non-secret deployment metadata. Do not write connection strings to disk.
$metadata = [ordered]@{
    SubscriptionId = $subscription
    ResourceGroup = $ResourceGroup
    Location = $Location
    StorageAccount = $storageName
    BlobContainer = "documents"
    ServiceBusNamespace = $serviceBusNs
    ServiceBusQueue = $queueName
    FunctionApp = $functionApp
    EventSubscription = $eventSubName
}
$metadata | ConvertTo-Json | Set-Content -Path (Join-Path $PSScriptRoot "deployment-output.json")

Write-Host "Next step: deploy FunctionApp using deploy-function.ps1"
Write-Host "Then create the Event Grid subscription using wire-eventgrid.ps1"
