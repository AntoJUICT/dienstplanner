using RestSharp;

namespace Dienstplanner.Api.Services;

// Looks up a street name for a postcode and house number at an external address service.
public class AddressLookup(string baseUrl)
{
    public IRestRequest BuildRequest(string postcode, string houseNumber)
    {
        var request = new RestRequest("addresses/{postcode}/{number}", Method.GET);
        request.AddUrlSegment("postcode", postcode.Replace(" ", "").ToUpperInvariant());
        request.AddUrlSegment("number", houseNumber);
        return request;
    }

    public async Task<string?> FindAsync(string postcode, string houseNumber)
    {
        var client = new RestClient(baseUrl);
        var response = await client.ExecuteAsync(BuildRequest(postcode, houseNumber));
        return response.IsSuccessful ? response.Content : null;
    }
}
