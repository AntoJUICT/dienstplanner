using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Dienstplanner.Api.Data;
using Dienstplanner.Api.Services;
using Microsoft.AspNetCore.Mvc.Testing;

namespace Dienstplanner.Tests;

public sealed class ApiFixture : WebApplicationFactory<Program>
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"dienstplanner-test-{Guid.NewGuid():N}.db");

    protected override void ConfigureWebHost(Microsoft.AspNetCore.Hosting.IWebHostBuilder builder) =>
        builder.UseSetting("ConnectionStrings:Default", $"Data Source={_dbPath}");

    public HttpClient ClientFor(int userId)
    {
        var client = CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", $"token-{userId}");
        return client;
    }

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
        try { File.Delete(_dbPath); } catch (IOException) { }
    }
}

public class AuthTests(ApiFixture api) : IClassFixture<ApiFixture>
{
    [Fact]
    public async Task Login_with_valid_credentials_returns_token()
    {
        var response = await api.CreateClient().PostAsJsonAsync("/auth/login",
            new { email = "planner@devries.example", password = "nep-wachtwoord-1" });
        response.EnsureSuccessStatusCode();
        var body = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("token-1", body.GetProperty("token").GetString());
    }

    [Fact]
    public async Task Login_with_wrong_password_is_rejected()
    {
        var response = await api.CreateClient().PostAsJsonAsync("/auth/login",
            new { email = "planner@devries.example", password = "fout" });
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task Jobs_require_authentication()
    {
        var response = await api.CreateClient().GetAsync("/jobs");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }
}

public class JobTests(ApiFixture api) : IClassFixture<ApiFixture>
{
    [Fact]
    public async Task List_returns_only_own_organisation()
    {
        var jobs = await api.ClientFor(1).GetFromJsonAsync<List<Job>>("/jobs");
        Assert.NotNull(jobs);
        Assert.NotEmpty(jobs);
        Assert.All(jobs, j => Assert.Equal(1, j.OrganisationId));
    }

    [Fact]
    public async Task Create_and_update_job()
    {
        var client = api.ClientFor(2);
        var start = new DateTimeOffset(2026, 12, 10, 9, 0, 0, TimeSpan.FromHours(1));
        var created = await client.PostAsJsonAsync("/jobs",
            new { title = "Nieuwe opdracht", startsAt = start, agreedEnd = start.AddHours(2), notes = "Eerste notitie" });
        Assert.Equal(HttpStatusCode.Created, created.StatusCode);
        var job = await created.Content.ReadFromJsonAsync<Job>();

        var updated = await client.PutAsJsonAsync($"/jobs/{job!.Id}",
            new { title = "Aangepaste opdracht", startsAt = start, agreedEnd = start.AddHours(3), notes = "Tweede notitie" });
        updated.EnsureSuccessStatusCode();
        var result = await updated.Content.ReadFromJsonAsync<Job>();
        Assert.Equal("Aangepaste opdracht", result!.Title);
        Assert.Equal(start.AddHours(3), result.AgreedEnd);
    }

    [Fact]
    public async Task Create_rejects_end_before_start()
    {
        var start = new DateTimeOffset(2026, 12, 10, 9, 0, 0, TimeSpan.FromHours(1));
        var response = await api.ClientFor(1).PostAsJsonAsync("/jobs",
            new { title = "Fout", startsAt = start, agreedEnd = start.AddHours(-1), notes = "" });
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task Update_job_of_other_organisation_is_not_found()
    {
        var start = new DateTimeOffset(2026, 12, 10, 9, 0, 0, TimeSpan.FromHours(1));
        var response = await api.ClientFor(1).PutAsJsonAsync("/jobs/4",
            new { title = "Overname", startsAt = start, agreedEnd = start.AddHours(1), notes = "" });
        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }
}

public class PlanningTests(ApiFixture api) : IClassFixture<ApiFixture>
{
    [Fact]
    public async Task Week_lists_days_in_order()
    {
        var days = await api.ClientFor(1).GetFromJsonAsync<JsonElement>("/planning/week?start=2026-12-07");
        var dates = days.EnumerateArray().Select(d => d.GetProperty("date").GetString()).ToList();
        Assert.Equal(dates.OrderBy(d => d).ToList(), dates);
        Assert.Equal("2026-12-07", dates[0]);
    }

    [Fact]
    public async Task Job_starting_soon_shows_in_this_weeks_planning()
    {
        var client = api.ClientFor(1);
        var start = DateTimeOffset.UtcNow.AddHours(1);
        var created = await client.PostAsJsonAsync("/jobs",
            new { title = "Spoedklus vandaag", startsAt = start, agreedEnd = start.AddHours(1), notes = "" });
        created.EnsureSuccessStatusCode();

        var today = DateTime.UtcNow.Date;
        var monday = today.AddDays(-(((int)today.DayOfWeek + 6) % 7));
        var days = await client.GetFromJsonAsync<JsonElement>($"/planning/week?start={monday:yyyy-MM-dd}");
        var titles = days.EnumerateArray().SelectMany(d => d.GetProperty("jobs").EnumerateArray())
            .Select(j => j.GetProperty("title").GetString()).ToList();
        Assert.Contains("Spoedklus vandaag", titles);
    }

    [Fact]
    public async Task Week_does_not_include_other_organisation()
    {
        var days = await api.ClientFor(1).GetFromJsonAsync<JsonElement>("/planning/week?start=2026-12-07");
        var titles = days.EnumerateArray().SelectMany(d => d.GetProperty("jobs").EnumerateArray())
            .Select(j => j.GetProperty("title").GetString()).ToList();
        Assert.DoesNotContain(titles, t => t!.Contains("Slagerij"));
    }
}

public class InvoiceTests(ApiFixture api) : IClassFixture<ApiFixture>
{
    [Fact(Skip = "Wacht op nieuwe afrondingsregels van de boekhouding")]
    public void Vat_is_rounded_once_over_the_net_total()
    {
        var invoice = new Invoice
        {
            Lines =
            [
                new InvoiceLine { Quantity = 1, UnitPrice = 0.50m },
                new InvoiceLine { Quantity = 1, UnitPrice = 0.50m },
                new InvoiceLine { Quantity = 1, UnitPrice = 0.50m },
            ],
        };
        InvoiceCalculator.Apply(invoice);
        Assert.Equal(0.32m, invoice.Vat);
    }

    [Fact]
    public void Vat_of_a_single_line()
    {
        var invoice = new Invoice { Lines = [new InvoiceLine { Quantity = 2, UnitPrice = 100m }] };
        InvoiceCalculator.Apply(invoice);
        Assert.Equal(200m, invoice.Net);
        Assert.Equal(42m, invoice.Vat);
        Assert.Equal(242m, invoice.Gross);
    }

    [Fact]
    public async Task Seeded_invoice_totals_are_consistent()
    {
        var invoices = await api.ClientFor(1).GetFromJsonAsync<List<Invoice>>("/invoices");
        Assert.All(invoices!, i => Assert.Equal(i.Net + i.Vat, i.Gross));
    }

    [Fact]
    public async Task Create_invoice_for_own_job()
    {
        var response = await api.ClientFor(2).PostAsJsonAsync("/invoices", new
        {
            jobId = 5,
            lines = new[] { new { description = "Airco unit", quantity = 2, unitPrice = 499.00m } },
        });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var invoice = await response.Content.ReadFromJsonAsync<Invoice>();
        Assert.Equal(998.00m, invoice!.Net);
        Assert.Equal(209.58m, invoice.Vat);
    }

    [Fact]
    public async Task Create_invoice_for_other_organisation_job_is_not_found()
    {
        var response = await api.ClientFor(1).PostAsJsonAsync("/invoices", new
        {
            jobId = 5,
            lines = new[] { new { description = "X", quantity = 1, unitPrice = 1m } },
        });
        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task Create_invoice_rejects_empty_lines()
    {
        var response = await api.ClientFor(1).PostAsJsonAsync("/invoices", new { jobId = 1, lines = Array.Empty<object>() });
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }
}
