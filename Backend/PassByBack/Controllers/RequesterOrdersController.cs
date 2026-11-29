using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using PassByBack.Authorization;
using PassByBack.Models.RequesterOrders;
using PassByBack.Services;

namespace PassByBack.Controllers;

[ApiController]
[Route("api/requester")]
[Authorize(Policy = AppPolicies.RequireDeliveryRequester)]
public sealed class RequesterOrdersController(RequesterOrderService service) : ControllerBase
{
    [HttpGet("shipments")]
    public async Task<IActionResult> GetShipments(CancellationToken ct) =>
        await WithSqlErrors(async () => Ok(await service.GetShipmentsAsync(UserId(), ct)));

    [HttpPost("shipments")]
    public async Task<IActionResult> CreateShipment([FromBody] ShipmentRequest request, CancellationToken ct) =>
        await WithSqlErrors(async () => Ok(await service.CreateShipmentAsync(UserId(), request, ct)));

    [HttpPut("shipments/{id:long}")]
    public async Task<IActionResult> UpdateShipment(long id, [FromBody] ShipmentRequest request, CancellationToken ct)
    {
        var shipment = await WithSqlErrors(async () => await service.UpdateShipmentAsync(UserId(), id, request, ct));
        return shipment is null ? NotFound() : Ok(shipment);
    }

    [HttpGet("orders")]
    public async Task<IActionResult> GetOrders(CancellationToken ct) =>
        await WithSqlErrors(async () => Ok(await service.GetOrdersAsync(UserId(), ct)));

    [HttpPost("orders")]
    public async Task<IActionResult> CreateOrder([FromBody] RequesterOrderRequest request, CancellationToken ct)
    {
        var order = await WithSqlErrors(async () => await service.CreateOrderAsync(UserId(), request, ct));
        return order is null ? Problem("The requester order could not be created.") : Ok(order);
    }

    [HttpGet("orders/{id:long}")]
    public async Task<IActionResult> GetOrder(long id, CancellationToken ct)
    {
        var order = await service.GetOrderAsync(UserId(), id, ct);
        return order is null ? NotFound() : Ok(order);
    }

    [HttpPut("orders/{id:long}")]
    public async Task<IActionResult> UpdateOrder(long id, [FromBody] RequesterOrderRequest request, CancellationToken ct)
    {
        var order = await WithSqlErrors(async () => await service.UpdateOrderAsync(UserId(), id, request, ct));
        return order is null ? Conflict(new { message = "Замовлення не знайдено або його вже не можна редагувати." }) : Ok(order);
    }

    [HttpPost("orders/{id:long}/publish")]
    public Task<IActionResult> Publish(long id, CancellationToken ct) => SetStatus(id, "Published", ct);

    [HttpPost("orders/{id:long}/unpublish")]
    public Task<IActionResult> Unpublish(long id, CancellationToken ct) => SetStatus(id, "Private", ct);

    [HttpPost("orders/{id:long}/cancel")]
    public Task<IActionResult> Cancel(long id, CancellationToken ct) => SetStatus(id, "Cancelled", ct);

    private async Task<IActionResult> SetStatus(long id, string status, CancellationToken ct)
    {
        try
        {
            var result = await service.SetOrderStatusAsync(UserId(), id, status, ct);
            return result is null ? NotFound() : Ok(result);
        }
        catch (SqlException ex) when (ex.Number is 51623 or 51624) { return NotFound(); }
        catch (SqlException ex) when (ex.Number is 51625 or 51626 or 51627 or 51628 or 51629)
        {
            return Conflict(new { message = "Статус замовлення не можна змінити через його поточний стан або активну угоду." });
        }
    }

    private long UserId() => long.TryParse(User.FindFirst("sub")?.Value, out var id) ? id : 0;

    private static async Task<T> WithSqlErrors<T>(Func<Task<T>> action)
    {
        try { return await action(); }
        catch (SqlException ex) when (ex.Number is 547 or 51014)
        {
            throw new BadHttpRequestException("Перевірте посилку та координати замовлення.");
        }
    }
}
