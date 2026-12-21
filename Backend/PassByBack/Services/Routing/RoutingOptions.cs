namespace PassByBack.Services.Routing;

/// <summary>Секція конфігурації <c>Routing</c>.</summary>
public sealed class RoutingOptions
{
    public const string SectionName = "Routing";

    /// <summary>Адреса osrm-routed, наприклад http://osrm:5000 у docker compose.</summary>
    public string BaseUrl { get; set; } = "http://localhost:5000";

    /// <summary>Профіль OSRM у URL (driving для образу з car.lua).</summary>
    public string Profile { get; set; } = "driving";

    public int TimeoutSeconds { get; set; } = 10;

    /// <summary>
    /// Скільки найближчих за геодезичною оцінкою кандидатів уточнюється дорожнім маршрутом.
    /// Решта в пагінованій видачі не з'являється.
    /// </summary>
    public int MaxCandidates { get; set; } = 100;

    /// <summary>Кандидатів в одному запиті до матриці (OSRM за замовчуванням обмежує таблицю 100 точками).</summary>
    public int MatrixChunkSize { get; set; } = 25;
}
