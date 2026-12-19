using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;
using PassByBack.Data;
using PassByBack.Services.Deals;

if (args.Length != 1 || args[0] is not ("--run-deal-154" or "--check-deal-154"))
{
    Console.WriteLine("Integration test skipped. Explicit --run-deal-154 is required; it records SIM attempts on deal 154.");
    return;
}

var source = new ConfigurationBuilder().AddUserSecrets(typeof(AppDbContext).Assembly).Build();
var cs = source.GetConnectionString("DefaultConnection") ?? throw new Exception("Connection is not configured.");
var parsed = new SqlConnectionStringBuilder(cs);
if (parsed.UserID != "passby_backend") throw new Exception("Unexpected SQL principal.");
IConfiguration Config(string outcome) => new ConfigurationBuilder().AddConfiguration(source).AddInMemoryCollection(
    new Dictionary<string, string?>
    {
        ["SimPayments:Enabled"] = "true", ["SimPayments:Server"] = parsed.DataSource,
        ["SimPayments:Database"] = parsed.InitialCatalog, ["SimPayments:MerchantAccountId"] = "1",
        ["SimPayments:Result"] = outcome
    }).Build();
var options = new DbContextOptionsBuilder<AppDbContext>().UseSqlServer(cs, o => o.UseNetTopologySuite()).Options;
if (args[0] == "--check-deal-154")
{
    await using var verify = new AppDbContext(options);
    var before = await new DealService(verify).GetAsync(19, 154, CancellationToken.None);
    if (before?.Status != "AwaitingHandover" || before.Payment.IsAuthorizationSucceeded != true ||
        before.Participants.DelivererUserId != 48 || before.Participants.DeliveryRequesterUserId != 19)
        throw new Exception("Deal 154 is not in the expected post-authorization state.");
    async Task Expect(long actor, string operation, string error)
    {
        await using var db = new AppDbContext(options);
        var service = new SimPaymentService(db, new DealService(db), Config("Succeeded"), new TestEnvironment());
        try { await service.ExecuteAsync(actor, 154, operation, CancellationToken.None); }
        catch (DealException ex) when (ex.Error.Code == error) { return; }
        throw new Exception($"Expected {error} for {operation}.");
    }
    await Expect(48, "Authorization", "requester_only");
    await Expect(19, "CourierPayout", "deliverer_only");
    await Expect(long.MaxValue, "Authorization", "deal_not_found");
    await Expect(19, "Authorization", "sim_payment_conflict");
    await Expect(19, "Settlement", "sim_payment_conflict");
    var count = await verify.Database.SqlQuery<int>($"SELECT COUNT(*) AS [Value] FROM dbo.WFPOperationAttempt WHERE negotiationId = {154L}").SingleAsync();
    if (count != 2) throw new Exception("Unexpected payment attempt count.");
    Console.WriteLine("PASS: post-restart status, wrong roles, nonparticipant, repeated authorization and premature settlement; no new attempts.");
    return;
}
await using (var verify = new AppDbContext(options))
{
    var before = await new DealService(verify).GetAsync(19, 154, CancellationToken.None);
    if (before is null || before.Status != "AwaitingPaymentAuthorization" || before.Participants.DelivererUserId != 48 ||
        before.Participants.DeliveryRequesterUserId != 19 || before.Payment.IsAuthorizationSucceeded ||
        before.Payment.IsPaymentOutcomeUncertain || before.Payment.HasPaymentInconsistency)
        throw new Exception("Deal 154 is no longer in the expected initial state.");
    var count = await verify.Database.SqlQuery<int>($"SELECT COUNT(*) AS [Value] FROM dbo.WFPOperationAttempt WHERE negotiationId = {154L}").SingleAsync();
    if (count != 0) throw new Exception("Deal 154 already has payment attempts; refusing to run.");
}

async Task<string> Execute(string outcome)
{
    await using var db = new AppDbContext(options);
    var service = new SimPaymentService(db, new DealService(db), Config(outcome), new TestEnvironment());
    try { return (await service.ExecuteAsync(19, 154, "Authorization", CancellationToken.None)).Result; }
    catch (DealException ex) { return ex.Error.Code; }
}

if (await Execute("ProviderRejected") != "ProviderRejected") throw new Exception("Expected a simulated rejection.");
var concurrent = await Task.WhenAll(Execute("Succeeded"), Execute("Succeeded"));
if (concurrent.Count(x => x == "Succeeded") != 1 || concurrent.Count(x => x == "sim_payment_conflict") != 1)
    throw new Exception("Concurrent SIM authorization did not produce one success and one conflict: " + string.Join(", ", concurrent));
if (await Execute("Succeeded") != "sim_payment_conflict") throw new Exception("Repeated authorization must not execute a later operation.");
await using (var verify = new AppDbContext(options))
{
    var after = await new DealService(verify).GetAsync(19, 154, CancellationToken.None);
    var count = await verify.Database.SqlQuery<int>($"SELECT COUNT(*) AS [Value] FROM dbo.WFPOperationAttempt WHERE negotiationId = {154L} AND operationCode = 'Authorization' AND attemptStatusCode = 'Succeeded'").SingleAsync();
    if (after?.Status != "AwaitingHandover" || after.Payment.IsAuthorizationSucceeded != true || count != 1)
        throw new Exception("Expected one persisted successful authorization and AwaitingHandover.");
}
Console.WriteLine("PASS: one rejection, concurrent authorization, repeat, persisted state and exactly one successful attempt for deal 154.");

sealed class TestEnvironment : IHostEnvironment
{
    public string EnvironmentName { get; set; } = "Development";
    public string ApplicationName { get; set; } = "PassByBack";
    public string ContentRootPath { get; set; } = ".";
    public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
}
