# AI-200 Event Grid + Service Bus Document Processor

A small .NET 8 demo for the AI-200 study group.

## What this demonstrates

```text
Blob Storage
    |
    | BlobCreated
    v
Event Grid
    |
    v
Azure Function (.NET 8 isolated)
    |
    | DocumentProcessingRequested
    v
Service Bus Queue
    |
    v
.NET Worker
    |
    +--> download document
    +--> simulate AI summary
    +--> Complete message
```

It also includes a deliberate failure path:

```text
Worker fails
   |
   v
Abandon
   |
   v
Service Bus redelivery
   |
   v
after MaxDeliveryCount -> DLQ
```

The default worker uses `AI_MODE=text` so we can demonstrate the messaging architecture without needing an Azure OpenAI deployment.

## Prerequisites

- Azure subscription
- Azure CLI
- .NET 8 SDK
- PowerShell 7 or Windows PowerShell 5.1
- Azure Functions Core Tools is recommended for local Function development
- Permission to create Resource Groups, Storage, Service Bus and Function Apps

## 1. Download / clone

Open this folder in VS Code.

The two applications are:

- `FunctionApp` — Event Grid trigger that sends a message to Service Bus
- `Worker` — .NET Worker that receives and processes Service Bus messages

## 2. Create Azure resources

From the repository root:

```powershell
.\scripts\setup.ps1 -Location "australiaeast"
```

The script creates:

- Resource Group
- Storage Account
- `documents` Blob container
- Standard Service Bus namespace
- `document-processing` queue
- .NET 8 isolated Function App
- required Function App settings

It writes non-secret resource names to:

```text
scripts/deployment-output.json
```

Connection strings are NOT written to that file.

If your subscription requires a specific subscription:

```powershell
.\scripts\setup.ps1 `
  -SubscriptionId "<YOUR_SUBSCRIPTION_ID>" `
  -ResourceGroup "<YOUR_RESOURCEGROUP_NAME>"
```

## 3. Deploy the Function App

```powershell
.\scripts\deploy-function.ps1 -ResourceGroup "<YOUR_RESOURCEGROUP_NAME>"
```

This runs:

```text
dotnet publish
    ->
zip published output
    ->
az functionapp deployment source config-zip
```

The Function is named:

```text
DocumentUploaded
```

## 4. Connect Blob Storage to Event Grid

After the Function is deployed:

```powershell
.\scripts\wire-eventgrid.ps1 -ResourceGroup "<YOUR_RESOURCEGROUP_NAME>"
```

This creates an Event Grid subscription on the Storage Account for:

```text
Microsoft.Storage.BlobCreated
```

and sends matching events to:

```text
DocumentUploaded
```

Microsoft supports Azure Function destinations directly from Event Grid using an Azure Function resource ID.

## 5. Run the worker locally

The worker reads the resource names from `scripts/deployment-output.json` and retrieves the connection strings from Azure using your current CLI identity.

Run:

```powershell
.\scripts\run-worker.ps1
```

You should see:

```text
Document worker started.
```

Keep this terminal open.

## 6. Upload a document

For the simplest demo, use the included `sample/sample.txt`. The starter worker deliberately avoids PDF extraction so the messaging concepts are not hidden by document-parsing setup.

Upload a small text file to:

```text
Storage Account
  -> containers
     -> documents
```

For the easiest demo, use:

```text
sample.txt
```

Example contents:

```text
This document describes an AI document processing workflow.
The application receives a document, processes it asynchronously,
generates a summary, and stores the result.
```

You can upload through the Azure Portal.

> **Event Grid endpoint note:** `DocumentUploaded` is an Event Grid-triggered Function, not a normal HTTP API. The setup script creates the Event Grid subscription using the Azure Function resource ID, so you do not need to copy or expose a webhook URL manually.

## 7. Watch the flow

You should see:

```text
Blob uploaded
    |
    v
Event Grid
    |
    v
DocumentUploaded Function
    |
    v
Service Bus: document-processing
    |
    v
.NET Worker
    |
    v
Demo AI summary
```

The worker should log the message and a summary.

## 8. Demonstrate failure / retry

Upload a file containing `fail` in the filename, for example:

```text
fail.txt
```

The worker intentionally throws an exception for this filename.

The flow is:

```text
Receive
  |
  X processing fails
  |
Abandon
  |
redelivery
  |
repeat
  |
MaxDeliveryCount reached
  |
Dead-letter queue
```

The queue created by the setup script has:

```text
MaxDeliveryCount = 5
```

Inspect the dead-letter queue in the Azure Portal.

This is a teaching/demo setting, not a production recommendation.

### Testing without uploading a file (Service Bus Explorer)

You can trigger both behaviours by hand from the Portal:
**Service Bus namespace → Queues → `document-processing` → Service Bus Explorer**,
switch to **Send Mode**, and send a JSON body.

**Transient failure → retry / DLQ.** Send:

```json
{ "documentId": "fail" }
```

The worker throws *before* it touches storage, so it does not need a real blob.
Because `AutoCompleteMessages = false`, the message is abandoned and Service Bus
redelivers it until `MaxDeliveryCount` sends it to the DLQ.

> Demo moment: "Because the message wasn't successfully completed, Service Bus
> makes it available again — Peek-Lock, not delete-on-receive." Switch Service
> Bus Explorer to **Peek Mode** and *Peek from start* to see it still sitting
> there after a failed attempt.

**Poison message → dead-letter immediately.** Send:

```json
{ "documentId": null, "blobName": null }
```

A message with no `documentId` can never be processed, so the worker calls
`DeadLetterMessageAsync` with reason `InvalidMessage` right away — no retries.

## 9. Function App settings

The Function App needs:

| Setting | Replace with |
|---|---|
| `AzureWebJobsStorage` | Storage Account connection string |
| `FUNCTIONS_WORKER_RUNTIME` | `dotnet-isolated` |
| `ServiceBusConnection` | Service Bus namespace connection string |
| `ServiceBusQueueName` | `document-processing` |

The setup script configures these automatically.

For local Function development, copy:

```text
FunctionApp/local.settings.json.example
```

to:

```text
FunctionApp/local.settings.json
```

and replace:

```text
<STORAGE_CONNECTION_STRING>
<SERVICE_BUS_CONNECTION_STRING>
```

Never commit `local.settings.json`.

## 10. Worker settings

The worker requires:

| Environment variable | Example |
|---|---|
| `ServiceBusConnection` | `<SERVICE_BUS_CONNECTION_STRING>` |
| `ServiceBusQueueName` | `document-processing` |
| `StorageConnection` | `<STORAGE_CONNECTION_STRING>` |
| `AI_MODE` | `text/azure-openai` |

The `run-worker.ps1` script populates these automatically from Azure.

If you prefer to run manually:

```powershell
$env:ServiceBusConnection = "<SERVICE_BUS_CONNECTION_STRING>"
$env:ServiceBusQueueName = "document-processing"
$env:StorageConnection = "<STORAGE_CONNECTION_STRING>"
$env:AI_MODE = "text"

dotnet run --project .\Worker
```

## 11. Azure OpenAI summary (real call)

By default (`AI_MODE=text`) the worker returns a placeholder summary so the
Event Grid + Service Bus demo stays independent from model deployment/access.

Set `AI_MODE=azure-openai` and the worker makes a real call instead:

```text
Service Bus
    |
    v
Worker  --(extracted text)-->  Azure OpenAI (Responses API)
    |                                  |
    |<--------- summary ---------------+
    v
results/<documentId>.json
```

Required environment variables in this mode:

```text
AI_MODE=azure-openai
AZURE_OPENAI_ENDPOINT=https://<RESOURCE>.cognitiveservices.azure.com/openai/v1
AZURE_OPENAI_DEPLOYMENT=<YOUR_DEPLOYMENT_NAME>
```

The worker uses the OpenAI .NET Responses API. It constructs a reusable
`ResponsesClient`, sends a `CreateResponseOptions` request, and reads the
summary using `GetOutputText()`.

The current implementation authenticates through `AzureCliCredential`. Run
`az login` with an identity that has permission to use the Azure OpenAI model.
For local development this avoids probing the Azure VM managed-identity
endpoint.

## 13. AI-200 mapping

This demo maps to the following exam concepts:

- Asynchronous messaging
- Azure Service Bus queues
- Topics and subscriptions
- Reliable message processing
- Retry and dead-lettering
- At-least-once delivery
- Event Grid
- Event-driven architecture
- Azure Functions
- AI backend processing
