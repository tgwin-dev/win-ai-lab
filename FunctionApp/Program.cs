using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

var host = new HostBuilder()
    .ConfigureFunctionsWorkerDefaults()   // <-- changed from ConfigureFunctionsWebApplication()
    .ConfigureServices(services =>
    {
        var serviceBusConnection =
            Environment.GetEnvironmentVariable("ServiceBusConnection")
            ?? throw new InvalidOperationException("ServiceBusConnection app setting is missing.");

        var queueName =
            Environment.GetEnvironmentVariable("ServiceBusQueueName")
            ?? throw new InvalidOperationException("ServiceBusQueueName app setting is missing.");

        services.AddSingleton(new Azure.Messaging.ServiceBus.ServiceBusClient(serviceBusConnection));
        services.AddSingleton(sp =>
        {
            var client = sp.GetRequiredService<Azure.Messaging.ServiceBus.ServiceBusClient>();
            return client.CreateSender(queueName);
        });
    })
    .Build();

await host.RunAsync();