using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace PassByBack.DTO.Users;

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ChangeEmailRequest(
    [Required, EmailAddress, StringLength(320)] string EmailAddress,
    [Required, StringLength(1024)] string CurrentPassword);

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ChangePasswordRequest(
    [Required, StringLength(1024)] string CurrentPassword,
    [Required, StringLength(1024, MinimumLength = 12)] string NewPassword);
