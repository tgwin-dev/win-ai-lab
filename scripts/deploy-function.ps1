param(
    [string]$ResourceGroup = "",
    [string]$FunctionApp = ""
)

$ErrorActionPreference = "Stop"

function Invoke-AzCli {
    param([string[]]$Arguments)
    & az @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI command failed: az $($Arguments -join ' ')"
    }
}

if (-not $FunctionApp) {
    $output = Get-Content (Join-Path $PSScriptRoot "deployment-output.json") | ConvertFrom-Json
    $FunctionApp = $output.FunctionApp
    $ResourceGroup = $output.ResourceGroup
}

$project = Resolve-Path (Join-Path $PSScriptRoot "..\FunctionApp")
$publish = Join-Path $project "publish"
$zip = Join-Path $project "functionapp.zip"

Write-Host "Publishing Function App locally..."
dotnet publish $project -c Release -o $publish
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed." }

if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $publish "*") -DestinationPath $zip -Force

Write-Host "Deploying $FunctionApp..."
Invoke-AzCli @(
    "functionapp", "deployment", "source", "config-zip",
    "--resource-group", $ResourceGroup,
    "--name", $FunctionApp,
    "--src", $zip
)

Write-Host "Function deployment completed." -ForegroundColor Green
