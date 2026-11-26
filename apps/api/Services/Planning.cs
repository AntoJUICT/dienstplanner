using Dienstplanner.Api.Data;

namespace Dienstplanner.Api.Services;

public static class Planning
{
    public static readonly TimeZoneInfo Amsterdam = TimeZoneInfo.FindSystemTimeZoneById("Europe/Amsterdam");

    public static DateOnly LocalDate(DateTimeOffset moment) =>
        DateOnly.FromDateTime(moment.UtcDateTime);

    public static IEnumerable<IGrouping<DateOnly, Job>> Week(IEnumerable<Job> jobs, DateOnly start) =>
        jobs.Where(j => LocalDate(j.StartsAt) >= start && LocalDate(j.StartsAt) < start.AddDays(7))
            .OrderBy(j => j.StartsAt)
            .GroupBy(j => LocalDate(j.StartsAt));
}
