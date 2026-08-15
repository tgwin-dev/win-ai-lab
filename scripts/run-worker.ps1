$ErrorActionPreference = "Stop"

$output = Get-Content (Join-Path $PSScriptRoot "deployment-output.json") | ConvertFrom-Json
$settingsPath = Join-Path $PSScriptRoot "..\Worker\appsettings.json"

if (-not (Test-Path -LiteralPath $settingsPath)) {
    throw "Worker settings file was not found: $settingsPath"
}

$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
$aiMode = ([string]$settings.AI_MODE).Trim().ToLowerInvariant()

if ($aiMode -notin @("text", "azure-openai")) {
    throw "AI_MODE in appsettings.json must be either 'text' or 'azure-openai'."
}

$storage = az storage account show-connection-string `
    --resource-group $output.ResourceGroup `
    --name $output.StorageAccount `
    --query connectionString -o tsv

$sb = az servicebus namespace authorization-rule keys list `
    --resource-group $output.ResourceGroup `
    --namespace-name $output.ServiceBusNamespace `
    --name RootManageSharedAccessKey `
    --query primaryConnectionString -o tsv

$env:ServiceBusConnection = $sb
$env:ServiceBusQueueName = $output.ServiceBusQueue
$env:StorageConnection = $storage
$env:AI_MODE = $AiMode

if ($AiMode -eq "azure-openai") {
    $openAiEndpoint = [string]$settings.AZURE_OPENAI_ENDPOINT
    $openAiDeployment = [string]$settings.AZURE_OPENAI_DEPLOYMENT

    if ([string]::IsNullOrWhiteSpace($openAiEndpoint) -or
        [string]::IsNullOrWhiteSpace($openAiDeployment) -or
        $openAiEndpoint.StartsWith("<") -or
        $openAiDeployment.StartsWith("<")) {
        throw "AI_MODE 'azure-openai' requires real AZURE_OPENAI_ENDPOINT and AZURE_OPENAI_DEPLOYMENT values in Worker/appsettings.json."
    }

    $env:AZURE_OPENAI_ENDPOINT = $OpenAiEndpoint
    $env:AZURE_OPENAI_DEPLOYMENT = $OpenAiDeployment
}

$worker = Resolve-Path (Join-Path $PSScriptRoot "..\Worker")

Write-Host "Starting local worker. Press Ctrl+C to stop." -ForegroundColor Cyan
Write-Host "AI mode: $aiMode (loaded from $settingsPath)" -ForegroundColor DarkGray
dotnet run --project $worker
