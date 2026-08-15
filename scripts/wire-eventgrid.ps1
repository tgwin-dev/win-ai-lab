param(
    [string]$ResourceGroup = ""
)

$ErrorActionPreference = "Stop"

function Invoke-AzCli {
    param([string[]]$Arguments)
    & az @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI command failed: az $($Arguments -join ' ')"
    }
}

$output = Get-Content (Join-Path $PSScriptRoot "deployment-output.json") | ConvertFrom-Json
$ResourceGroup = $output.ResourceGroup
$storageName = $output.StorageAccount
$functionApp = $output.FunctionApp
$eventSubName = $output.EventSubscription

$storageId = az storage account show `
    --resource-group $ResourceGroup `
    --name $storageName `
    --query id -o tsv

$functionId = "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$ResourceGroup/providers/Microsoft.Web/sites/$functionApp/functions/DocumentUploaded"

Write-Host "Creating Event Grid subscription..."
Invoke-AzCli @(
    "eventgrid", "event-subscription", "create",
    "--name", $eventSubName,
    "--source-resource-id", $storageId,
    "--endpoint-type", "azurefunction",
    "--endpoint", $functionId,
    "--included-event-types", "Microsoft.Storage.BlobCreated"
)

Write-Host "Event Grid subscription created." -ForegroundColor Green
