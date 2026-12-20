package com.edids.auth;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public final class AuthDtos {
    private AuthDtos() {}

    public static final String MOBILE = "^[6-9][0-9]{9}$";
    public static final String ROLE = "^(CUSTOMER|RETAILER|OWNER|FARM_STAFF)$";

    public record OtpSend(@NotBlank @Pattern(regexp = MOBILE, message = "must be a valid 10-digit mobile") String mobile,
                          @NotBlank @Pattern(regexp = ROLE) String role) {}

    public record OtpVerify(@NotBlank @Pattern(regexp = MOBILE) String mobile,
                            @NotBlank @Pattern(regexp = ROLE) String role,
                            @NotBlank @Pattern(regexp = "^[0-9]{6}$") String otp,
                            @Size(max = 100) String fullName) {}

    public record PasswordLogin(@NotBlank @Pattern(regexp = MOBILE) String mobile,
                                @NotBlank @Pattern(regexp = ROLE) String role,
                                @NotBlank @Size(max = 100) String password) {}

    public record Refresh(@NotBlank String refreshToken) {}

    public record Tokens(String accessToken, long expiresIn, String refreshToken, long userId, String role,
                         Long retailerId, String fullName, boolean newUser) {}
}
