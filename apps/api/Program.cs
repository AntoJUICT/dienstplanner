using Dienstplanner.Api.Data;
using Dienstplanner.Api.Services;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddScoped<JobService>();
builder.Services.AddFeedback();
builder.Services.AddDbContext<AppDb>(o =>
    o.UseSqlite(builder.Configuration.GetConnectionString("Default") ?? "Data Source=dienstplanner.db"));

var app = builder.Build();

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<AppDb>();
    db.Database.EnsureCreated();
    Seed.Run(db);
}

// Demo authentication: the token is "token-<userId>". Not for production use.
async Task<AppUser?> CurrentUser(HttpContext ctx, AppDb db)
{
    const string prefix = "Bearer token-";
    var header = ctx.Request.Headers.Authorization.ToString();
    if (!header.StartsWith(prefix)) return null;
    return int.TryParse(header[prefix.Length..], out var id) ? await db.Users.FindAsync(id) : null;
}

app.MapGet("/health", () => Results.Ok(new { status = "ok" }));

app.MapPost("/auth/login", async (LoginRequest req, AppDb db) =>
{
    var user = await db.Users.FirstOrDefaultAsync(u => u.Email == req.Email && u.Password == req.Password);
    return user is null
        ? Results.Unauthorized()
        : Results.Ok(new { token = $"token-{user.Id}", name = user.Name, organisationId = user.OrganisationId });
});

app.MapGet("/jobs", async (HttpContext ctx, AppDb db) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    // SQLite cannot order DateTimeOffset, so sort in memory.
    var list = await db.Jobs.Where(j => j.OrganisationId == user.OrganisationId).ToListAsync();
    return Results.Ok(list.OrderBy(j => j.StartsAt));
});

app.MapGet("/jobs/{id:int}", async (int id, HttpContext ctx, AppDb db) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    var job = await db.Jobs.FirstOrDefaultAsync(j => j.Id == id);
    return job is null ? Results.NotFound() : Results.Ok(job);
});

app.MapPost("/jobs", async (JobInput input, HttpContext ctx, AppDb db, JobService jobs) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    if (string.IsNullOrWhiteSpace(input.Title) || input.AgreedEnd <= input.StartsAt) return Results.BadRequest();
    var job = await jobs.CreateAsync(user.OrganisationId, input);
    return Results.Created($"/jobs/{job.Id}", job);
});

app.MapPut("/jobs/{id:int}", async (int id, JobInput input, HttpContext ctx, AppDb db, JobService jobs) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    if (string.IsNullOrWhiteSpace(input.Title) || input.AgreedEnd <= input.StartsAt) return Results.BadRequest();
    var job = await jobs.UpdateAsync(user.OrganisationId, id, input);
    return job is null ? Results.NotFound() : Results.Ok(job);
});

app.MapGet("/planning/week", async (DateOnly start, HttpContext ctx, AppDb db) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    var jobs = await db.Jobs.Where(j => j.OrganisationId == user.OrganisationId).ToListAsync();
    var days = Planning.Week(jobs, start)
        .Select(g => new { date = g.Key, jobs = g.Select(j => new { j.Id, j.Title, j.StartsAt, j.AgreedEnd }) });
    return Results.Ok(days);
});

app.MapGet("/invoices", async (HttpContext ctx, AppDb db) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    return Results.Ok(await db.Invoices.Include(i => i.Lines).Where(i => i.OrganisationId == user.OrganisationId).ToListAsync());
});

app.MapGet("/invoices/{id:int}", async (int id, HttpContext ctx, AppDb db) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    var invoice = await db.Invoices.Include(i => i.Lines).FirstOrDefaultAsync(i => i.Id == id);
    return invoice is null ? Results.NotFound() : Results.Ok(invoice);
});

app.MapPost("/invoices", async (InvoiceInput input, HttpContext ctx, AppDb db) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    var job = await db.Jobs.FirstOrDefaultAsync(j => j.Id == input.JobId && j.OrganisationId == user.OrganisationId);
    if (job is null) return Results.NotFound();
    if (input.Lines.Count == 0 || input.Lines.Any(l => l.Quantity <= 0 || l.UnitPrice < 0)) return Results.BadRequest();
    var invoice = new Invoice
    {
        OrganisationId = user.OrganisationId,
        JobId = job.Id,
        Lines = input.Lines.Select(l => new InvoiceLine { Description = l.Description, Quantity = l.Quantity, UnitPrice = l.UnitPrice }).ToList(),
    };
    InvoiceCalculator.Apply(invoice);
    db.Invoices.Add(invoice);
    try
    {
        await db.SaveChangesAsync();
    }
    catch (Exception)
    {
        return Results.Ok(invoice);
    }
    return Results.Created($"/invoices/{invoice.Id}", invoice);
});

app.MapGet("/address-lookup", async (string postcode, string number, HttpContext ctx, AppDb db, IConfiguration config) =>
{
    var user = await CurrentUser(ctx, db);
    if (user is null) return Results.Unauthorized();
    var lookup = new AddressLookup(config["AddressService:BaseUrl"] ?? "https://adressen.example.invalid");
    var street = await lookup.FindAsync(postcode, number);
    return street is null ? Results.NotFound() : Results.Ok(new { street });
});

app.MapFeedback();

app.Run();

record LoginRequest(string Email, string Password);
record LineInput(string Description, int Quantity, decimal UnitPrice);
record InvoiceInput(int JobId, List<LineInput> Lines);

public partial class Program;
