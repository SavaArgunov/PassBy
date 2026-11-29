using System.Security.Cryptography;
using System.Text;

namespace PassByBack.Services.Deals;

/// <summary>
/// Секретні коди підтвердження передачі (pickup) та отримання (delivery) посилки.
///
/// Коди генеруються в момент погодження угоди обома сторонами й зберігаються
/// в CollaborativeDeal зашифрованими (AES-256-GCM), щоб їх можна було показати
/// відправнику та отримувачу повторно (наприклад, як QR). Кур'єр кодів не бачить:
/// він вводить код, який йому показують при передачі посилки.
///
/// Формат шифротексту: [версія 1 байт][nonce 12][tag 16][код].
/// </summary>
public sealed class DealConfirmationCodes
{
    private const byte FormatVersion = 1;
    private const int NonceSize = 12;
    private const int TagSize = 16;
    private const int CodeLength = 8;

    // Без символів, які легко сплутати: 0/O, 1/I/L.
    private const string Alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

    private readonly byte[] _key;

    public DealConfirmationCodes(byte[] key)
    {
        if (key.Length != 32)
        {
            throw new InvalidOperationException("Deals:ConfirmationCodeKey must be a base64-encoded 32-byte key.");
        }

        _key = key;
    }

    public static DealConfirmationCodes FromConfiguration(IConfiguration configuration)
    {
        var value = configuration["Deals:ConfirmationCodeKey"]
            ?? throw new InvalidOperationException("Deals:ConfirmationCodeKey is missing.");

        try
        {
            return new DealConfirmationCodes(Convert.FromBase64String(value));
        }
        catch (FormatException)
        {
            throw new InvalidOperationException("Deals:ConfirmationCodeKey must be a base64-encoded 32-byte key.");
        }
    }

    public string Generate() => RandomNumberGenerator.GetString(Alphabet, CodeLength);

    public byte[] Protect(string code)
    {
        var plaintext = Encoding.ASCII.GetBytes(code);
        var result = new byte[1 + NonceSize + TagSize + plaintext.Length];
        result[0] = FormatVersion;

        var nonce = result.AsSpan(1, NonceSize);
        var tag = result.AsSpan(1 + NonceSize, TagSize);
        var ciphertext = result.AsSpan(1 + NonceSize + TagSize);

        RandomNumberGenerator.Fill(nonce);
        using var aes = new AesGcm(_key, TagSize);
        aes.Encrypt(nonce, plaintext, ciphertext, tag);

        return result;
    }

    public string Unprotect(byte[] protectedCode)
    {
        if (protectedCode.Length <= 1 + NonceSize + TagSize || protectedCode[0] != FormatVersion)
        {
            throw new CryptographicException("Unsupported confirmation code format.");
        }

        var nonce = protectedCode.AsSpan(1, NonceSize);
        var tag = protectedCode.AsSpan(1 + NonceSize, TagSize);
        var ciphertext = protectedCode.AsSpan(1 + NonceSize + TagSize);
        var plaintext = new byte[ciphertext.Length];

        using var aes = new AesGcm(_key, TagSize);
        aes.Decrypt(nonce, ciphertext, tag, plaintext);

        return Encoding.ASCII.GetString(plaintext);
    }

    /// <summary>Порівняння введеного коду зі збереженим за сталий час, без урахування регістру та пробілів.</summary>
    public bool Matches(byte[]? protectedCode, string? suppliedCode)
    {
        if (protectedCode is null || string.IsNullOrWhiteSpace(suppliedCode))
        {
            return false;
        }

        var expected = Encoding.ASCII.GetBytes(Unprotect(protectedCode));
        var supplied = Encoding.ASCII.GetBytes(
            suppliedCode.Replace(" ", string.Empty).Replace("-", string.Empty).ToUpperInvariant());

        return CryptographicOperations.FixedTimeEquals(expected, supplied);
    }
}
