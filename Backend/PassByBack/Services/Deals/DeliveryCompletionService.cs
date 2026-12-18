using PassByBack.DTO.Deals;
using PassByBack.Models.Views;

namespace PassByBack.Services.Deals;

public sealed class DeliveryCompletionService(DeliveryStageService stages)
{
    public async Task<DeliveryCompletionResponse> GetAsync(long userId, long dealId, CancellationToken cancellationToken) =>
        ToResponse(await stages.GetAsync(userId, dealId, cancellationToken), null);

    public async Task<DeliveryCompletionResponse> ConfirmAsync(long userId, long dealId, string? deliveryCode,
        CancellationToken cancellationToken)
    {
        var (deal, wasRecorded) = await stages.ConfirmAsync(userId, dealId, DeliveryStageService.Delivery,
            deliveryCode, cancellationToken);
        return ToResponse(deal, wasRecorded);
    }

    private static DeliveryCompletionResponse ToResponse(CollaborativeDealDetails deal, bool? wasRecorded) =>
        new(deal.NegotiationId, deal.DealExecutionStatusCode, deal.IsDeliveryConfirmed, deal.DeliveryConfirmedAtUtc,
            deal.DeliveryConfirmedByUserId, wasRecorded);
}
