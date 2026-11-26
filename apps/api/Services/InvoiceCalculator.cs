using Dienstplanner.Api.Data;

namespace Dienstplanner.Api.Services;

public static class InvoiceCalculator
{
    public const decimal VatRate = 0.21m;

    public static void Apply(Invoice invoice)
    {
        invoice.Net = invoice.Lines.Sum(l => l.Quantity * l.UnitPrice);
        invoice.Vat = invoice.Lines.Sum(l => Math.Round(l.Quantity * l.UnitPrice * VatRate, 2, MidpointRounding.AwayFromZero));
        invoice.Gross = invoice.Net + invoice.Vat;
    }
}
