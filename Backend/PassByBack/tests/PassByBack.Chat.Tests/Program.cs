using Microsoft.EntityFrameworkCore;
using NetTopologySuite.Geometries;
using PassByBack.Data;
using PassByBack.Models.Views;
using PassByBack.Services.Chat;
using PassByBack.Services.Deals;

// Executable regression suite: exits nonzero on any failure. Uses in-memory views, never a real database.
var checks = 0;
void Check(bool valid, string description)
{
    if (!valid) throw new Exception(description);
    checks++;
}
async Task ExpectError(Func<Task> action, DealError error)
{
    try { await action(); }
    catch (DealException ex)
    {
        Check(ex.Error == error, $"Expected {error.Code}; got {ex.Error.Code}");
        return;
    }
    throw new Exception($"Expected {error.Code}");
}

const long deliverer = 11, requester = 12, receiver = 13, stranger = 99, phoneOnly = 14;
var now = new DateTime(2026, 12, 21, 12, 0, 0, DateTimeKind.Utc);
var options = new DbContextOptionsBuilder<AppDbContext>().UseInMemoryDatabase(Guid.NewGuid().ToString()).Options;
await using var db = new ChatTestDbContext(options);
var point = new Point(35, 48) { SRID = 4326 };

db.DelivererIntentDetails.Add(new DelivererIntentDetails
{
    DelivererIntentId = 100, AuthorDelivererUserId = deliverer, StartingCoordinates = point, EndCoordinates = point,
    OrderStatusCode = "Published", DepartureTimeAtUtc = now, CreatedAtUtc = now
});
db.DeliveryRequesterIntentDetails.Add(new DeliveryRequesterIntentDetails
{
    DeliveryRequesterIntentId = 200, AuthorDeliveryRequesterUserId = requester, ReceivingCoordinates = point,
    DestinationCoordinates = point, OrderStatusCode = "Published", CreatedAtUtc = now, ShipmentName = "x"
});
// Взаємодія 1: ліміт 3 (Unilateral), угоди немає. Взаємодія 2: Mutual з погодженою угодою. Взаємодія 3: архівна.
db.InteractionContextDetails.AddRange(
    new InteractionContextDetails { InteractionContextId = 1, DelivererIntentId = 100, DeliveryRequesterIntentId = 200,
        InteractionStatusCode = "Unilateral", RequestInitiatorCode = "Deliverer", MaxNumberMessages = 3,
        MessageCount = 3, CanSendMessage = true },
    new InteractionContextDetails { InteractionContextId = 2, DelivererIntentId = 100, DeliveryRequesterIntentId = 200,
        InteractionStatusCode = "Mutual", RequestInitiatorCode = "Deliverer", MessageCount = 4, CanSendMessage = true },
    new InteractionContextDetails { InteractionContextId = 3, DelivererIntentId = 100, DeliveryRequesterIntentId = 200,
        InteractionStatusCode = "Mutual", RequestInitiatorCode = "Deliverer", IsArchived = true, CanSendMessage = false });
db.CollaborativeDealDetails.AddRange(
    new CollaborativeDealDetails { NegotiationId = 50, InteractionContextId = 2, CreatedAtUtc = now, AgreedAtUtc = now,
        IsAgreed = true, Currency = "UAH" },
    // Неузгоджена чернетка не розширює склад чату.
    new CollaborativeDealDetails { NegotiationId = 51, InteractionContextId = 1, CreatedAtUtc = now, Currency = "UAH" });
db.InteractionParticipantDetails.AddRange(
    new InteractionParticipantDetails { ParticipantId = 1, InteractionContextId = 2, NegotiationId = 50, UserId = requester,
        ParticipantRoleCode = "Sender", ParticipantStatusCode = "Active", InteractionParticipantRoleCode = "DeliveryRequester" },
    new InteractionParticipantDetails { ParticipantId = 2, InteractionContextId = 2, NegotiationId = 50, UserId = receiver,
        ParticipantRoleCode = "Receiver", ParticipantStatusCode = "Active", InteractionParticipantRoleCode = "ThirdParty" },
    new InteractionParticipantDetails { ParticipantId = 3, InteractionContextId = 2, NegotiationId = 50, UserId = null,
        ParticipantRoleCode = "Receiver", ParticipantStatusCode = "Pending", InteractionParticipantRoleCode = "ThirdParty" },
    // Отримувач неузгодженої чернетки в чат не потрапляє.
    new InteractionParticipantDetails { ParticipantId = 4, InteractionContextId = 1, NegotiationId = 51, UserId = receiver,
        ParticipantRoleCode = "Receiver", ParticipantStatusCode = "Active", InteractionParticipantRoleCode = "ThirdParty" });
for (var i = 1; i <= 5; i++)
{
    db.UserMessages.Add(new UserMessageRow { UserMessageId = i, InteractionContextId = 2, AuthorUserId = i % 2 == 0 ? deliverer : requester,
        UserMessageText = "m" + i, SentAtUtc = now.AddMinutes(i) });
}
db.UserMessages.Add(new UserMessageRow { UserMessageId = 6, InteractionContextId = 1, AuthorUserId = deliverer, UserMessageText = "other", SentAtUtc = now });
await db.SaveChangesAsync();

var chat = new ChatService(db);
var ct = CancellationToken.None;

// ---------- Область видимості ----------
var before = await chat.GetChatAsync(deliverer, 1, ct);
Check(before.Scope == "BeforeAgreement" && before.AgreedDealId is null, "Before agreement");
Check(before.Members.Select(x => x.UserId).Order().SequenceEqual([deliverer, requester]),
    "Before agreement only the courier and the requester: " + string.Join(",", before.Members.Select(x => x.UserId)));
await ExpectError(() => chat.GetChatAsync(receiver, 1, ct), ChatErrors.NotMember);
await ExpectError(() => chat.GetChatAsync(stranger, 1, ct), ChatErrors.NotMember);

var agreed = await chat.GetChatAsync(receiver, 2, ct);
Check(agreed.Scope == "Agreed" && agreed.AgreedDealId == 50, "After agreement");
Check(agreed.Members.Select(x => x.UserId).Order().SequenceEqual([deliverer, requester, receiver]),
    "After agreement: courier, sender and receiver (phone-only pending participant has no account)");
Check(agreed.MyRoles.SequenceEqual(["Receiver"]), "Receiver role");
Check((await chat.GetChatAsync(requester, 2, ct)).MyRoles.Order().SequenceEqual(["DeliveryRequester", "Sender"]),
    "Requester is also the sender");
await ExpectError(() => chat.GetChatAsync(phoneOnly, 2, ct), ChatErrors.NotMember);
await ExpectError(() => chat.GetChatAsync(deliverer, 404, ct), DealErrors.InteractionNotFound);

// ---------- Право надсилати ----------
Check(!before.CanSend && before.CannotSendReason == "limit_reached", "Message limit blocks sending");
Check(agreed.CanSend && agreed.CannotSendReason is null, "Mutual chat allows sending");
var archived = await chat.GetChatAsync(deliverer, 3, ct);
Check(!archived.CanSend && archived.CannotSendReason == "archived" && archived.IsArchived, "Archived chat");
await ExpectError(() => chat.SendAsync(deliverer, 1, "hi", ct), ChatErrors.LimitReached);
await ExpectError(() => chat.SendAsync(deliverer, 3, "hi", ct), ChatErrors.Archived);
await ExpectError(() => chat.SendAsync(stranger, 2, "hi", ct), ChatErrors.NotMember);
await ExpectError(() => chat.SendAsync(receiver, 1, "hi", ct), ChatErrors.NotMember);
await ExpectError(() => chat.SendAsync(deliverer, 2, "   ", ct), ChatErrors.InvalidText);
await ExpectError(() => chat.SendAsync(deliverer, 2, new string('x', 4001), ct), ChatErrors.InvalidText);

// ---------- Читання й пагінація ----------
var first = await chat.GetMessagesAsync(receiver, 2, 1, 2, false, ct);
Check(first.Items.Select(x => x.MessageId).SequenceEqual([1L, 2L]) && first.TotalCount == 5 && first.HasMore && first.Order == "asc",
    "Chronological first page");
var last = await chat.GetMessagesAsync(receiver, 2, 3, 2, false, ct);
Check(last.Items.Select(x => x.MessageId).SequenceEqual([5L]) && !last.HasMore, "Last page has no more");
var newest = await chat.GetMessagesAsync(receiver, 2, 1, 2, true, ct);
Check(newest.Items.Select(x => x.MessageId).SequenceEqual([5L, 4L]) && newest.Order == "desc", "Newest first");
Check(first.Items[0].IsMine == false && first.Items[0].AuthorRoles.Contains("Sender") && first.Items[1].AuthorRoles.SequenceEqual(["Deliverer"]),
    "Author roles and IsMine");
Check((await chat.GetMessagesAsync(deliverer, 2, 1, 50, false, ct)).Items.Count(x => x.IsMine) == 2, "IsMine per user");
Check((await chat.GetMessagesAsync(deliverer, 1, 1, 50, false, ct)).Items.Single().Text == "other", "Messages are isolated per interaction");
await ExpectError(() => chat.GetMessagesAsync(stranger, 2, 1, 50, false, ct), ChatErrors.NotMember);

// ---------- Нові повідомлення ----------
var news = await chat.GetNewMessagesAsync(receiver, 2, 3, 0, ct);
Check(news.Items.Select(x => x.MessageId).SequenceEqual([4L, 5L]) && news.LastMessageId == 5, "Only messages after the cursor");
var none = await chat.GetNewMessagesAsync(receiver, 2, 5, 0, ct);
Check(none.Items.Count == 0 && none.LastMessageId == 5, "No news keeps the cursor");
await ExpectError(() => chat.GetNewMessagesAsync(stranger, 2, 0, 0, ct), ChatErrors.NotMember);

// Long polling: повідомлення, яке з'являється під час очікування, повертається без повного перезавантаження.
await using var writer = new ChatTestDbContext(options);
var waiting = chat.GetNewMessagesAsync(receiver, 2, 5, 10, ct);
await Task.Delay(300);
writer.UserMessages.Add(new UserMessageRow { UserMessageId = 7, InteractionContextId = 2, AuthorUserId = deliverer,
    UserMessageText = "late", SentAtUtc = now.AddMinutes(10) });
await writer.SaveChangesAsync();
var delivered = await waiting;
Check(delivered.Items.Single().Text == "late" && delivered.LastMessageId == 7, "Long poll returns a message that arrives while waiting");

var sw = System.Diagnostics.Stopwatch.StartNew();
var timedOut = await chat.GetNewMessagesAsync(receiver, 2, 7, 1, ct);
Check(timedOut.Items.Count == 0 && sw.Elapsed >= TimeSpan.FromMilliseconds(900), "Long poll returns empty after the timeout");

Check(DealService.MaskPhone("+380991234567") == "+380*******67" && DealService.MaskPhone(null) is null, "Phone masking");
Console.WriteLine($"PASS: {checks} assertions");

sealed class ChatTestDbContext(DbContextOptions<AppDbContext> options) : AppDbContext(options)
{
    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        modelBuilder.Entity<DelivererIntentDetails>().HasKey(x => x.DelivererIntentId);
        modelBuilder.Entity<DeliveryRequesterIntentDetails>().HasKey(x => x.DeliveryRequesterIntentId);
        modelBuilder.Entity<InteractionContextDetails>().HasKey(x => x.InteractionContextId);
        modelBuilder.Entity<InteractionParticipantDetails>().HasKey(x => x.ParticipantId);
        modelBuilder.Entity<CollaborativeDealDetails>().HasKey(x => x.NegotiationId);
    }
}
