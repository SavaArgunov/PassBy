using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;

namespace PassByBack.Controllers;

[ApiController]
[Authorize]
[Route("api/users/me/payment-methods")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class PaymentMethodsController(AppDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<IReadOnlyList<PaymentMethodResponse>> Get(CancellationToken cancellationToken)
    {
        var userId = long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);
        var methods = await Query(db, userId).ToListAsync(cancellationToken);
        return methods.Select(x => new PaymentMethodResponse(x.PaymentMethodId, Mask(x.MaskedCardNumber), x.CardType)).ToList();
    }

    internal static IQueryable<PaymentMethodRow> Query(AppDbContext db, long userId) =>
        db.Database.SqlQuery<PaymentMethodRow>($"""
            SELECT paymentMethodId, maskedCardNumber, cardType
            FROM dbo.vUserPaymentMethodDetails
            WHERE userId = {userId} AND isActive = 1
            ORDER BY paymentMethodId DESC
            """);

    internal static string Mask(string value)
    {
        var digits = new string(value.Where(char.IsAsciiDigit).ToArray());
        return digits.Length >= 4 ? $"**** {digits[^4..]}" : "****";
    }
}

public sealed class PaymentMethodRow
{
    public long PaymentMethodId { get; set; }
    public string MaskedCardNumber { get; set; } = string.Empty;
    public string CardType { get; set; } = string.Empty;
}

public sealed record PaymentMethodResponse(long PaymentMethodId, string MaskedCardNumber, string CardType);
