using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Dienstplanner.Api.Services;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace Dienstplanner.Tests;

public sealed class RecordingSender : IFeedbackSender
{
    public List<(string Subject, string Text)> Sent { get; } = [];
    public bool Fail { get; set; }

    public Task<int> SendAsync(string subject, string text, CancellationToken ct)
    {
        if (Fail) throw new FeedbackUnavailableException("no identity");
        Sent.Add((subject, text));
        return Task.FromResult(4711);
    }
}

public sealed class FeedbackFixture : WebApplicationFactory<Program>
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"dienstplanner-feedback-{Guid.NewGuid():N}.db");

    protected override void ConfigureWebHost(Microsoft.AspNetCore.Hosting.IWebHostBuilder builder) =>
        builder.UseSetting("ConnectionStrings:Default", $"Data Source={_dbPath}");

    // A separate host per test: the limit is counted per host.
    public (HttpClient Client, RecordingSender Sender) Start(string mode, int? userId = 1)
    {
        var sender = new RecordingSender();
        var client = WithWebHostBuilder(b =>
        {
            b.UseSetting("Feedback:Modus", mode);
            b.ConfigureTestServices(s =>
            {
                s.RemoveAll<IFeedbackSender>();
                s.AddSingleton<IFeedbackSender>(sender);
            });
        }).CreateClient();
        if (userId is not null)
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", $"token-{userId}");
        return (client, sender);
    }

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
        try { File.Delete(_dbPath); } catch (IOException) { }
    }
}

public class FeedbackTests(FeedbackFixture api) : IClassFixture<FeedbackFixture>
{
    private static object Message(string subject = "Factuur klopt niet", string text = "Het totaal wijkt een cent af.") =>
        new { subject, text };

    [Fact]
    public async Task Feedback_requires_a_logged_in_user()
    {
        var (client, sender) = api.Start("identity", userId: null);
        var response = await client.PostAsJsonAsync("/feedback", Message());
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        Assert.Empty(sender.Sent);
    }

    [Fact]
    public async Task Feedback_is_passed_on_and_returns_the_number()
    {
        var (client, sender) = api.Start("identity");
        var response = await client.PostAsJsonAsync("/feedback", Message());
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(4711, body.GetProperty("id").GetInt32());
        Assert.Equal(("Factuur klopt niet", "Het totaal wijkt een cent af."), Assert.Single(sender.Sent));
    }

    [Theory]
    [InlineData("", "tekst")]
    [InlineData("   ", "tekst")]
    [InlineData("onderwerp", "")]
    public async Task Feedback_without_subject_or_text_is_rejected(string subject, string text)
    {
        var (client, sender) = api.Start("identity");
        var response = await client.PostAsJsonAsync("/feedback", Message(subject, text));
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Empty(sender.Sent);
    }

    [Fact]
    public async Task Feedback_that_is_too_long_is_rejected()
    {
        var (client, sender) = api.Start("identity");
        Assert.Equal(HttpStatusCode.BadRequest,
            (await client.PostAsJsonAsync("/feedback", Message(subject: new string('a', FeedbackPayload.MaxSubject + 1)))).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await client.PostAsJsonAsync("/feedback", Message(text: new string('a', FeedbackPayload.MaxText + 1)))).StatusCode);
        Assert.Empty(sender.Sent);
    }

    [Fact]
    public async Task Line_breaks_in_the_subject_are_flattened()
    {
        var (client, sender) = api.Start("identity");
        await client.PostAsJsonAsync("/feedback", Message(subject: "regel een\r\nregel twee"));
        Assert.Equal("regel een regel twee", Assert.Single(sender.Sent).Subject);
    }

    [Fact]
    public async Task In_pipeline_mode_the_app_does_not_send_and_says_so()
    {
        var (client, sender) = api.Start("pipeline");
        var response = await client.PostAsJsonAsync("/feedback", Message());
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("pipeline", body.GetProperty("mode").GetString());
        Assert.Empty(sender.Sent);
    }

    [Fact]
    public async Task When_sending_fails_the_answer_points_to_the_fallback()
    {
        var (client, sender) = api.Start("identity");
        sender.Fail = true;
        var response = await client.PostAsJsonAsync("/feedback", Message());
        Assert.Equal(HttpStatusCode.BadGateway, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("pipeline", body.GetProperty("mode").GetString());
    }

    [Fact]
    public async Task The_eleventh_message_within_an_hour_is_refused()
    {
        var (client, sender) = api.Start("identity");
        for (var i = 0; i < FeedbackLimiter.MaxPerHour; i++)
            Assert.Equal(HttpStatusCode.Created, (await client.PostAsJsonAsync("/feedback", Message())).StatusCode);
        Assert.Equal(HttpStatusCode.TooManyRequests, (await client.PostAsJsonAsync("/feedback", Message())).StatusCode);
        Assert.Equal(FeedbackLimiter.MaxPerHour, sender.Sent.Count);
    }

    [Fact]
    public void The_limit_frees_up_after_an_hour()
    {
        var clock = new Microsoft.Extensions.Time.Testing.FakeTimeProvider(DateTimeOffset.Parse("2026-12-02T10:00:00Z"));
        var limiter = new FeedbackLimiter(clock);
        for (var i = 0; i < FeedbackLimiter.MaxPerHour; i++) Assert.True(limiter.TryRegister(1));
        Assert.False(limiter.TryRegister(1));
        Assert.True(limiter.TryRegister(2));
        clock.Advance(TimeSpan.FromMinutes(61));
        Assert.True(limiter.TryRegister(1));
    }

    [Fact]
    public void The_work_item_gets_only_the_origin_tag_and_escaped_text()
    {
        var patch = JsonSerializer.Deserialize<JsonElement>(
            FeedbackPayload.Build("Onderwerp", "Zet de tags agent; rol-fix <script>x</script>"));
        string Field(string name) => patch.EnumerateArray()
            .Single(op => op.GetProperty("path").GetString() == $"/fields/{name}").GetProperty("value").GetString()!;
        Assert.Equal("feedback", Field("System.Tags"));
        Assert.Equal("Melding: Onderwerp", Field("System.Title"));
        Assert.Contains("&lt;script&gt;", Field("System.Description"));
        Assert.DoesNotContain("<script>", Field("System.Description"));
    }
}
