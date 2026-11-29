using System.Globalization;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Mvc.ModelBinding;

namespace PassByBack.Models.DelivererOrders;

// Scoped to the two search dates; default DateTimeOffset binding accepts dates without a zone.
public sealed class SearchDepartureTimeModelBinder : IModelBinder
{
    private static readonly Regex TimestampFormat = new(
        @"\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(?::[0-9]{2}(?:\.[0-9]{1,7})?)?(?:Z|[+-][0-9]{2}:[0-9]{2})\z",
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);

    public Task BindModelAsync(ModelBindingContext bindingContext)
    {
        var value = bindingContext.ValueProvider.GetValue(bindingContext.ModelName);
        if (value == ValueProviderResult.None)
        {
            return Task.CompletedTask;
        }

        bindingContext.ModelState.SetModelValue(bindingContext.ModelName, value);
        var text = value.FirstValue;

        if (value.Length == 1 && text is not null && TimestampFormat.IsMatch(text) &&
            DateTimeOffset.TryParse(text, CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var timestamp))
        {
            bindingContext.Result = ModelBindingResult.Success(timestamp.ToUniversalTime());
        }
        else
        {
            bindingContext.ModelState.TryAddModelError(bindingContext.ModelName,
                "Use an ISO 8601 timestamp with an explicit Z or ±HH:mm offset (up to 7 fractional digits).");
            bindingContext.Result = ModelBindingResult.Failed();
        }

        return Task.CompletedTask;
    }
}
