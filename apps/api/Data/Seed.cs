using Dienstplanner.Api.Services;

namespace Dienstplanner.Api.Data;

public static class Seed
{
    // All data is fictional. Passwords are obviously fake.
    public static void Run(AppDb db)
    {
        if (db.Organisations.Any()) return;

        db.Organisations.AddRange(
            new Organisation { Id = 1, Name = "Installatiebedrijf De Vries" },
            new Organisation { Id = 2, Name = "Koeltechniek Oost" });
        db.Users.AddRange(
            new AppUser { Id = 1, OrganisationId = 1, Email = "planner@devries.example", Name = "Sanne de Vries", Password = "nep-wachtwoord-1" },
            new AppUser { Id = 2, OrganisationId = 2, Email = "planner@koeltechniek-oost.example", Name = "Mark Oosterhuis", Password = "nep-wachtwoord-2" });

        // December 2026: Amsterdam is UTC+1.
        static DateTimeOffset T(int day, int hour, int min = 0) => new(2026, 12, day, hour, min, 0, TimeSpan.FromHours(1));
        db.Jobs.AddRange(
            new Job { Id = 1, OrganisationId = 1, Title = "Cv-ketel vervangen, Lindenlaan 12", StartsAt = T(7, 8), AgreedEnd = T(7, 12), Notes = "Sleutel ligt bij de buren." },
            new Job { Id = 2, OrganisationId = 1, Title = "Storing thermostaat, Kerkstraat 3", StartsAt = T(7, 13), AgreedEnd = T(7, 15), Notes = "" },
            new Job { Id = 3, OrganisationId = 1, Title = "Noodreparatie lekkage, Dorpsweg 88", StartsAt = T(9, 0, 30), AgreedEnd = T(9, 3), Notes = "Spoedklus, start na middernacht." },
            new Job { Id = 4, OrganisationId = 2, Title = "Koelcel onderhoud, Slagerij Bos", StartsAt = T(7, 9), AgreedEnd = T(7, 11), Notes = "" },
            new Job { Id = 5, OrganisationId = 2, Title = "Airco installeren, Kantoor Havenstraat", StartsAt = T(9, 8), AgreedEnd = T(9, 16), Notes = "Twee units." });

        // Compound orders: many small lines, so rounding behaviour shows in the totals.
        db.Invoices.AddRange(
            Make(1, 1, 1, ("Cv-ketel HR", 1, 1249.99m), ("Montage", 3, 62.50m), ("Afvoerset", 2, 14.95m)),
            Make(2, 1, 2, ("Thermostaat", 1, 89.95m), ("Voorrijkosten", 1, 35.00m)),
            Make(3, 2, 4, ("Koelmiddel R32", 7, 18.33m), ("Filterset", 5, 7.77m), ("Arbeid", 2, 71.15m),
                ("Afdichtring", 5, 0.50m), ("Slangklem", 10, 0.45m), ("Pakking", 3, 2.50m)));
        db.SaveChanges();
    }

    static Invoice Make(int id, int org, int jobId, params (string Desc, int Qty, decimal Price)[] lines)
    {
        var invoice = new Invoice
        {
            Id = id,
            OrganisationId = org,
            JobId = jobId,
            Lines = lines.Select(l => new InvoiceLine { Description = l.Desc, Quantity = l.Qty, UnitPrice = l.Price }).ToList(),
        };
        InvoiceCalculator.Apply(invoice);
        return invoice;
    }
}
