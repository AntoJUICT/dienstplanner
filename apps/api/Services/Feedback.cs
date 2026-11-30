using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Dienstplanner.Api.Data;

namespace Dienstplanner.Api.Services;

public record FeedbackInput(string? Subject, string? Text);

/// <summary>Thrown when the message cannot be handed over to the work item tracker.</summary>
public sealed class FeedbackUnavailableException(string message, Exception? inner = null) : Exception(message, inner);

public interface IFeedbackSender
{
    /// <summary>Creates a work item for the message and returns its number.</summary>
    Task<int> SendAsync(string subject, string text, CancellationToken ct);
}

/// <summary>Allows a fixed number of messages per user per hour.</summary>
public sealed class FeedbackLimiter(TimeProvider clock)
{
    public const int MaxPerHour = 10;
    private readonly Dictionary<int, List<DateTimeOffset>> _sent = [];

    public bool TryRegister(int userId)
    {
        var now = clock.GetUtcNow();
        lock (_sent)
        {
            if (!_sent.TryGetValue(userId, out var times)) _sent[userId] = times = [];
            times.RemoveAll(t => now - t >= TimeSpan.FromHours(1));
            if (times.Count >= MaxPerHour) return false;
            times.Add(now);
            return true;
        }
    }
}

public static class FeedbackPayload
{
    public const int MaxSubject = 120;
    public const int MaxText = 2000;

    /// <summary>
    /// The JSON patch for the work item. The text comes from a user: it is stored as escaped plain text,
    /// and the only tag says where the item came from. A person decides what happens with it next.
    /// </summary>
    public static string Build(string subject, string text) => JsonSerializer.Serialize(new object[]
    {
        new { op = "add", path = "/fields/System.Title", value = $"Melding: {subject}" },
        new { op = "add", path = "/fields/System.Description", value = $"<pre style=\"white-space:pre-wrap\">{WebUtility.HtmlEncode(text)}</pre>" },
        new { op = "add", path = "/fields/System.Tags", value = "feedback" },
    });
}

/// <summary>
/// Creates the work item in Azure DevOps with the identity of the app itself. No password or token is
/// stored: the platform hands out a short-lived token through IDENTITY_ENDPOINT.
/// </summary>
public sealed class AzureDevOpsFeedbackSender(HttpClient http, IConfiguration config) : IFeedbackSender
{
    private const string AzureDevOpsResource = "499b84ac-1321-427f-aa17-267ca6975798";
    // Not every process model has every type; try them in this order.
    private static readonly string[] Types = ["Bug", "Issue"];

    public async Task<int> SendAsync(string subject, string text, CancellationToken ct)
    {
        var org = config["Feedback:OrgUrl"]?.TrimEnd('/');
        var project = config["Feedback:Project"];
        if (string.IsNullOrEmpty(org) || string.IsNullOrEmpty(project))
            throw new FeedbackUnavailableException("Feedback:OrgUrl or Feedback:Project is not set.");

        var token = await TokenAsync(ct);
        foreach (var type in Types)
        {
            using var request = new HttpRequestMessage(HttpMethod.Post,
                $"{org}/{Uri.EscapeDataString(project)}/_apis/wit/workitems/${type}?api-version=7.1");
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
            request.Content = new StringContent(FeedbackPayload.Build(subject, text), Encoding.UTF8, "application/json-patch+json");
            try
            {
                using var response = await http.SendAsync(request, ct);
                if (!response.IsSuccessStatusCode) continue;
                using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
                return body.RootElement.GetProperty("id").GetInt32();
            }
            catch (Exception e) when (e is HttpRequestException or JsonException or KeyNotFoundException)
            {
                throw new FeedbackUnavailableException("The work item could not be created.", e);
            }
        }
        throw new FeedbackUnavailableException("The work item was refused. Does the identity of the app have access to the project?");
    }

    private async Task<string> TokenAsync(CancellationToken ct)
    {
        var endpoint = Environment.GetEnvironmentVariable("IDENTITY_ENDPOINT");
        var header = Environment.GetEnvironmentVariable("IDENTITY_HEADER");
        if (string.IsNullOrEmpty(endpoint) || string.IsNullOrEmpty(header))
            throw new FeedbackUnavailableException("The app has no identity here.");

        using var request = new HttpRequestMessage(HttpMethod.Get, $"{endpoint}?resource={AzureDevOpsResource}&api-version=2019-08-01");
        request.Headers.Add("X-IDENTITY-HEADER", header);
        try
        {
            using var response = await http.SendAsync(request, ct);
            response.EnsureSuccessStatusCode();
            using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
            return body.RootElement.GetProperty("access_token").GetString()
                ?? throw new FeedbackUnavailableException("The identity endpoint returned no token.");
        }
        catch (Exception e) when (e is HttpRequestException or JsonException or KeyNotFoundException)
        {
            throw new FeedbackUnavailableException("No token for Azure DevOps could be obtained.", e);
        }
    }
}

public static class FeedbackEndpoints
{
    public static IServiceCollection AddFeedback(this IServiceCollection services)
    {
        services.AddSingleton<FeedbackLimiter>();
        services.AddHttpClient<IFeedbackSender, AzureDevOpsFeedbackSender>(c => c.Timeout = TimeSpan.FromSeconds(15));
        return services;
    }

    public static void MapFeedback(this WebApplication app)
    {
        app.MapPost("/feedback", async (FeedbackInput input, HttpContext ctx, AppDb db, IConfiguration config,
            FeedbackLimiter limiter, IFeedbackSender sender, CancellationToken ct) =>
        {
            const string prefix = "Bearer token-";
            var header = ctx.Request.Headers.Authorization.ToString();
            var user = header.StartsWith(prefix) && int.TryParse(header[prefix.Length..], out var userId)
                ? await db.Users.FindAsync([userId], ct)
                : null;
            if (user is null) return Results.Unauthorized();

            var subject = string.Join(' ', (input.Subject ?? "").Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries)).Trim();
            var text = (input.Text ?? "").Trim();
            if (subject.Length is 0 or > FeedbackPayload.MaxSubject || text.Length is 0 or > FeedbackPayload.MaxText)
                return Results.BadRequest();
            if (!limiter.TryRegister(user.Id)) return Results.StatusCode(StatusCodes.Status429TooManyRequests);

            // In pipeline mode the app does not create the work item itself; the screen explains the other route.
            if (config["Feedback:Modus"] != "identity")
                return Results.Json(new { mode = "pipeline" }, statusCode: StatusCodes.Status503ServiceUnavailable);
            try
            {
                var id = await sender.SendAsync(subject, text, ct);
                return Results.Created($"/feedback/{id}", new { id });
            }
            catch (FeedbackUnavailableException e)
            {
                app.Logger.LogWarning("Feedback could not be sent: {Reason}", e.Message);
                return Results.Json(new { mode = "pipeline" }, statusCode: StatusCodes.Status502BadGateway);
            }
        });
    }
}
