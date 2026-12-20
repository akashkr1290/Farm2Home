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

    static String sha(String s) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8)));
    }
}
