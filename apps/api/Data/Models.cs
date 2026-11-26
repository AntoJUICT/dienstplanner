namespace Dienstplanner.Api.Data;

public class Organisation
{
    public int Id { get; set; }
    public string Name { get; set; } = "";
}

public class AppUser
{
    public int Id { get; set; }
    public int OrganisationId { get; set; }
    public string Email { get; set; } = "";
    public string Name { get; set; } = "";
    public string Password { get; set; } = "";
}

public class Job
{
    public int Id { get; set; }
    public int OrganisationId { get; set; }
    public string Title { get; set; } = "";
    public DateTimeOffset StartsAt { get; set; }
    public DateTimeOffset AgreedEnd { get; set; }
    public string Notes { get; set; } = "";
}

public class Invoice
{
    public int Id { get; set; }
    public int OrganisationId { get; set; }
    public int JobId { get; set; }
    public List<InvoiceLine> Lines { get; set; } = [];
    public decimal Net { get; set; }
    public decimal Vat { get; set; }
    public decimal Gross { get; set; }
}

public class InvoiceLine
{
    public int Id { get; set; }
    public int InvoiceId { get; set; }
    public string Description { get; set; } = "";
    public int Quantity { get; set; }
    public decimal UnitPrice { get; set; }
}
