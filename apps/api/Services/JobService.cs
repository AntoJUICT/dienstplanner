using Dienstplanner.Api.Data;
using Microsoft.EntityFrameworkCore;

namespace Dienstplanner.Api.Services;

public record JobInput(string Title, DateTimeOffset StartsAt, DateTimeOffset AgreedEnd, string? Notes);

// All job changes go through this service.
public class JobService(AppDb db)
{
    public async Task<Job> CreateAsync(int organisationId, JobInput input)
    {
        var job = new Job
        {
            OrganisationId = organisationId,
            Title = input.Title,
            StartsAt = input.StartsAt,
            AgreedEnd = input.AgreedEnd,
            Notes = input.Notes ?? "",
        };
        db.Jobs.Add(job);
        await db.SaveChangesAsync();
        return job;
    }

    public async Task<Job?> UpdateAsync(int organisationId, int id, JobInput input)
    {
        var job = await db.Jobs.FirstOrDefaultAsync(j => j.Id == id && j.OrganisationId == organisationId);
        if (job is null) return null;
        job.Title = input.Title;
        job.StartsAt = input.StartsAt;
        job.AgreedEnd = input.AgreedEnd;
        job.Notes = input.Notes ?? "";
        await db.SaveChangesAsync();
        return job;
    }
}
