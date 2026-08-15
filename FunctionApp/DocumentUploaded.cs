using System.Text.Json;
using Azure.Messaging.EventGrid;
using Azure.Messaging.ServiceBus;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace FunctionApp;

public sealed class DocumentUploaded
{
    private readonly ServiceBusSender _sender;
    private readonly ILogger<DocumentUploaded> _logger;

    public DocumentUploaded(ServiceBusSender sender, ILogger<DocumentUploaded> logger)
    {
        _sender = sender;
        _logger = logger;
    }

    [Function(nameof(DocumentUploaded))]
    public async Task Run(
        [EventGridTrigger] EventGridEvent eventGridEvent,
        CancellationToken cancellationToken)
    {
        _logger.LogInformation(
            "Event received: {EventType}; Subject: {Subject}",
            eventGridEvent.EventType,
            eventGridEvent.Subject);

        // Blob Storage's BlobCreated event puts the blob URL in data.url.
        using var data = JsonDocument.Parse(eventGridEvent.Data.ToString());

        var blobUrl = data.RootElement.TryGetProperty("url", out var urlElement)
            ? urlElement.GetString()
            : null;

        if (string.IsNullOrWhiteSpace(blobUrl))
        {
            _logger.LogWarning("BlobCreated event did not contain data.url. Event ignored.");
            return;
        }

        var blobName = ExtractBlobName(blobUrl);

        var processingRequest = new
        {
            documentId = Guid.NewGuid().ToString("N"),
            blobUrl,
            blobName,
            eventType = eventGridEvent.EventType,
            requestedAtUtc = DateTimeOffset.UtcNow
        };

        var messageBody = JsonSerializer.Serialize(processingRequest);

        var message = new ServiceBusMessage(messageBody)
        {
            ContentType = "application/json",
            Subject = "DocumentProcessingRequested",
            MessageId = processingRequest.documentId
        };

        await _sender.SendMessageAsync(message, cancellationToken);

        _logger.LogInformation(
            "Queued document {BlobName} for processing. MessageId: {MessageId}",
            blobName,
            message.MessageId);
    }

    private static string ExtractBlobName(string blobUrl)
    {
        var uri = new Uri(blobUrl);
        var path = uri.AbsolutePath.Trim('/');
        var firstSlash = path.IndexOf('/');

        return firstSlash >= 0
            ? Uri.UnescapeDataString(path[(firstSlash + 1)..])
            : Uri.UnescapeDataString(path);
    }
}
