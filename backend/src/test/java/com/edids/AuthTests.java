package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

class AuthTests extends IntegrationTestBase {

    @Test
    void customerOtpLoginRegistersAndRefreshRotates() throws Exception {
        String m = mobile();
        json(post("/api/v1/auth/otp/send"), null, "{\"mobile\":\"%s\",\"role\":\"CUSTOMER\"}".formatted(m), 200);
        // resend inside 30 s is rate-limited
        json(post("/api/v1/auth/otp/send"), null, "{\"mobile\":\"%s\",\"role\":\"CUSTOMER\"}".formatted(m), 429);
        // replace the random OTP with a known one
        db.sql("UPDATE otp_requests SET otp_hash = ? WHERE mobile = ?").params(sha(m + ":123456"), m).update();
        json(post("/api/v1/auth/otp/verify"), null, "{\"mobile\":\"%s\",\"role\":\"CUSTOMER\",\"otp\":\"000000\"}".formatted(m), 422);
        JsonNode t = json(post("/api/v1/auth/otp/verify"), null,
                "{\"mobile\":\"%s\",\"role\":\"CUSTOMER\",\"otp\":\"123456\",\"fullName\":\"Ravi\"}".formatted(m), 200);
        assertThat(t.get("newUser").asBoolean()).isTrue();
        assertThat(t.get("role").asText()).isEqualTo("CUSTOMER");
        get("/api/v1/customer/profile", t.get("accessToken").asText(), 200);

        String refresh = t.get("refreshToken").asText();
        JsonNode t2 = json(post("/api/v1/auth/refresh"), null, "{\"refreshToken\":\"%s\"}".formatted(refresh), 200);
        assertThat(t2.get("accessToken").asText()).isNotBlank();
        json(post("/api/v1/auth/refresh"), null, "{\"refreshToken\":\"%s\"}".formatted(refresh), 401); // rotated
    }

    @Test
    void unknownRetailerCannotRequestOtpAndNoTokenIs401() throws Exception {
        json(post("/api/v1/auth/otp/send"), null, "{\"mobile\":\"%s\",\"role\":\"RETAILER\"}".formatted(mobile()), 404);
        get("/api/v1/admin/dashboard", null, 401);
        get("/api/v1/admin/dashboard", ownerToken, 200);
    }

    private String account(String m, String email) {
        return "{\"fullName\":\"Ravi\",\"mobile\":\"%s\",\"email\":\"%s\",\"password\":\"first-pass-1\",\"language\":\"en\"}".formatted(m, email);
    }

    private void knownCode(String email, String purpose) throws Exception {
        db.sql("UPDATE account_otps SET otp_hash = ? WHERE destination = ? AND purpose = ?")
                .params(sha(email + ":" + purpose + ":123456"), email, purpose).update();
    }

    private JsonNode register(String m, String email) throws Exception {
        json(post("/api/v1/auth/register"), null, account(m, email), 200);
        knownCode(email, "REGISTER");
        return json(post("/api/v1/auth/register/verify"), null, "{\"destination\":\"%s\",\"otp\":\"123456\"}".formatted(email), 200);
    }

    private JsonNode login(String login, String password, int status) throws Exception {
        return json(post("/api/v1/auth/login"), null,
                "{\"login\":\"%s\",\"role\":\"CUSTOMER\",\"password\":\"%s\"}".formatted(login, password), status);
    }

    @Test
    void customerRegistersWithEmailCodeAndSignsInWithMobileOrEmail() throws Exception {
        String m = mobile(), email = "ravi" + m + "@example.com";
        json(post("/api/v1/auth/register"), null, account(m, "Ravi" + m + "@Example.com"), 200);
        json(post("/api/v1/auth/register"), null, account(m, email), 429); // resend inside 30 s
        login(m, "first-pass-1", 401); // no account before the code is confirmed
        knownCode(email, "REGISTER");
        String verify = "{\"destination\":\"%s\",\"otp\":\"%s\"}";
        json(post("/api/v1/auth/register/verify"), null, verify.formatted(email, "000000"), 422);
        JsonNode t = json(post("/api/v1/auth/register/verify"), null, verify.formatted(email, "123456"), 200);
        assertThat(t.get("newUser").asBoolean()).isTrue();
        assertThat(t.get("fullName").asText()).isEqualTo("Ravi");
        json(post("/api/v1/auth/register/verify"), null, verify.formatted(email, "123456"), 422); // used once

        login(m, "first-pass-1", 200);
        login(email.toUpperCase(), "first-pass-1", 200);
        login(m, "wrong-pass-1", 401);
        json(post("/api/v1/auth/register"), null, account(m, "x" + email), 409);
        json(post("/api/v1/auth/register"), null, account(mobile(), email), 409);
        // the confirmed email cannot be swapped from the profile
        String token = t.get("accessToken").asText();
        JsonNode p = json(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put("/api/v1/customer/profile"), token,
                "{\"fullName\":\"Ravi K\",\"email\":\"other@example.com\"}", 200);
        assertThat(p.get("email").asText()).isEqualToIgnoringCase(email);
    }

    @Test
    void wrongCodesAreLimitedAndSmsIsRefusedWithoutProvider() throws Exception {
        String m = mobile(), email = "a" + m + "@example.com";
        json(post("/api/v1/auth/register"), null, account(m, email), 200);
        knownCode(email, "REGISTER");
        String bad = "{\"destination\":\"%s\",\"otp\":\"000000\"}".formatted(email);
        for (int i = 0; i < 3; i++) json(post("/api/v1/auth/register/verify"), null, bad, 422);
        json(post("/api/v1/auth/register/verify"), null, bad.replace("000000", "123456"), 429);
        assertThat(get("/api/v1/auth/options", null, 200).get("sms").asBoolean()).isFalse();
        json(post("/api/v1/auth/register"), null,
                "{\"fullName\":\"Ravi\",\"mobile\":\"%s\",\"password\":\"first-pass-1\",\"channel\":\"SMS\"}".formatted(mobile()), 422);
        json(post("/api/v1/auth/register"), null,
                "{\"fullName\":\"Ravi\",\"mobile\":\"%s\",\"password\":\"first-pass-1\"}".formatted(mobile()), 400);
    }

    @Test
    void forgottenPasswordIsResetWithEmailCode() throws Exception {
        String m = mobile(), email = "b" + m + "@example.com";
        String refresh = register(m, email).get("refreshToken").asText();
        String forgot = "{\"login\":\"%s\",\"role\":\"CUSTOMER\"}";
        json(post("/api/v1/auth/password/forgot"), null, forgot.formatted(mobile()), 200); // unknown account: same answer
        json(post("/api/v1/auth/password/forgot"), null, forgot.formatted(m), 200);
        knownCode(email, "RESET");
        String reset = "{\"login\":\"%s\",\"role\":\"CUSTOMER\",\"otp\":\"%s\",\"newPassword\":\"second-pass-2\"}";
        json(post("/api/v1/auth/password/reset"), null, reset.formatted(mobile(), "123456"), 422);
        json(post("/api/v1/auth/password/reset"), null, reset.formatted(m, "000000"), 422);
        json(post("/api/v1/auth/password/reset"), null, reset.formatted(m, "123456"), 204);
        login(m, "first-pass-1", 401);
        login(m, "second-pass-2", 200);
        json(post("/api/v1/auth/refresh"), null, "{\"refreshToken\":\"%s\"}".formatted(refresh), 401); // old phone logged out
    }

    static String sha(String s) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8)));
    }
}
