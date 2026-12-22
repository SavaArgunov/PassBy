using System.ComponentModel.DataAnnotations;

namespace PassByBack.DTO.Users;

public sealed record CreateTrustedRequest([param: Range(typeof(long), "1", "9223372036854775807")] long ReceiverUserId);
public sealed record TrustedRequest(long RequestId, long InitiatorUserId, long ReceiverUserId, string? ConnectionCode, DateTime RequestSentAtUtc, long? ConnectionId, DateTime? ConnectionCreatedAtUtc);
public sealed record TrustedPublicRole(string RoleCode, string? GivenName, string? FamilyName);
public sealed record TrustedPerson(long UserId, long ConnectionId, DateTime? ConnectedAtUtc, IReadOnlyList<TrustedPublicRole> PublicRoles);
public sealed record SearchTrustedUserRequest([param: Required, RegularExpression(@"\A\+[1-9][0-9]{1,14}\z")] string PhoneNumber);
public sealed record TrustedUserSearchResult(long UserId, IReadOnlyList<TrustedPublicRole> PublicRoles);
