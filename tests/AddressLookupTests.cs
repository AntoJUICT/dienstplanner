using Dienstplanner.Api.Services;
using RestSharp;

namespace Dienstplanner.Tests;

public class AddressLookupTests
{
    [Fact]
    public void Request_uses_normalised_postcode_and_number()
    {
        var request = new AddressLookup("https://adressen.example.invalid").BuildRequest("1234 ab", "12");

        Assert.Equal(Method.GET, request.Method);
        Assert.Equal("addresses/{postcode}/{number}", request.Resource);
        Assert.Contains(request.Parameters, p => p.Name == "postcode" && (string?)p.Value == "1234AB");
        Assert.Contains(request.Parameters, p => p.Name == "number" && (string?)p.Value == "12");
    }
}
