package com.edids.auth;

import com.fasterxml.jackson.annotation.JsonAlias;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public final class AuthDtos {
    private AuthDtos() {}

    public static final String MOBILE = "^[6-9][0-9]{9}$";
    public static final String ROLE = "^(CUSTOMER|RETAILER|OWNER|FARM_STAFF|ADMIN)$";

    public record OtpSend(@NotBlank @Pattern(regexp = MOBILE, message = "must be a valid 10-digit mobile") String mobile,
                          @NotBlank @Pattern(regexp = ROLE) String role) {}

    public record OtpVerify(@NotBlank @Pattern(regexp = MOBILE) String mobile,
                            @NotBlank @Pattern(regexp = ROLE) String role,
                            @NotBlank @Pattern(regexp = "^[0-9]{6}$") String otp,
                            @Size(max = 100) String fullName) {}

    /** login: mobile number or confirmed email. "mobile" is accepted for older apps. */
    public record PasswordLogin(@NotBlank @Size(max = 120) @JsonAlias("mobile") String login,
                                @NotBlank @Pattern(regexp = ROLE) String role,
                                @NotBlank @Size(max = 100) String password) {}

    public record Register(@NotBlank @Size(min = 2, max = 100) String fullName,
                           @NotBlank @Pattern(regexp = MOBILE, message = "must be a valid 10-digit mobile") String mobile,
                           @Email @Size(max = 120) String email,
                           @NotBlank @Size(min = 8, max = 72) String password,
                           @Pattern(regexp = "EMAIL|SMS") String channel,
                           @Pattern(regexp = "hi|en") String language) {}

    /** destination: the email or mobile the code was sent to. */
    public record RegisterVerify(@NotBlank @Size(max = 120) String destination,
                                 @NotBlank @Pattern(regexp = "^[0-9]{6}$") String otp) {}

    public record ForgotPassword(@NotBlank @Size(max = 120) String login,
                                 @NotBlank @Pattern(regexp = ROLE) String role) {}

    public record ResetPassword(@NotBlank @Size(max = 120) String login,
                                @NotBlank @Pattern(regexp = ROLE) String role,
                                @NotBlank @Pattern(regexp = "^[0-9]{6}$") String otp,
                                @NotBlank @Size(min = 8, max = 72) String newPassword) {}

    public record Refresh(@NotBlank String refreshToken) {}

    public record Tokens(String accessToken, long expiresIn, String refreshToken, long userId, String role,
                         Long retailerId, String fullName, boolean newUser) {}
}
