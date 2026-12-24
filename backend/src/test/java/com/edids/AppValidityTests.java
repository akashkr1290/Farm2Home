package com.edids;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.time.LocalDate;
import java.time.ZoneId;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** The admin's last day for the app: what is locked, what still works, and who may change it. */
class AppValidityTests extends IntegrationTestBase {
    @Autowired com.edids.validity.AppValidity validity;
    @Autowired PasswordEncoder encoder;

    @AfterEach
    void noLimit() { db.sql("DELETE FROM app_validity").update(); }

    @Test
    void afterTheEndOnlyOpenOrdersCanBeFinishedUntilTheAdminExtends() throws Exception {
        long adminId = user("ADMIN", mobile(), null);
        db.sql("UPDATE users SET password_hash = ? WHERE id = ?").params(encoder.encode("Admin-pass-1"), adminId).update();
        String admin = token(adminId, "ADMIN", null);
        String pin = pincode();
        long p = product("Valid", 7);
        batch(p, 100, LocalDate.now().plusDays(10));
        long shop = retailer(pin, 11.5, 71.5);
        stockShop(shop, p, 50);
        String shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        Customer c = customer(pin, 11.5, 71.5);
        long orderId = om.readTree(order(c, p, 10, "COD").getResponse().getContentAsString()).get("id").asLong();

        LocalDate today = LocalDate.now(ZoneId.of("Asia/Kolkata"));
        json(post("/api/v1/admin/validity"), ownerToken, "{\"validUntil\":\"2099-01-01\"}", 403);
        json(post("/api/v1/admin/validity"), admin, "{\"validUntil\":\"" + today.minusDays(1) + "\"}", 400);
        assertThat(json(post("/api/v1/admin/validity"), admin, "{\"validUntil\":\"" + today + "\"}", 200).get("daysLeft").asInt()).isZero();
        get("/api/v1/admin/dashboard", ownerToken, 200); // the last day still counts

        json(post("/api/v1/admin/validity/stop"), admin, "{\"password\":\"wrong\"}", 422);
        assertThat(json(post("/api/v1/admin/validity/stop"), admin, "{\"password\":\"Admin-pass-1\"}", 200).get("ended").asBoolean()).isTrue();
        assertThat(get("/api/v1/admin/dashboard", ownerToken, 403).get("code").asText()).isEqualTo("APP_ENDED");
        assertThat(get("/api/v1/retailer/inventory", shopToken, 403).get("code").asText()).isEqualTo("APP_ENDED");
        assertThat(get("/api/v1/me/app-status", shopToken, 200).get("ended").asBoolean()).isTrue();
        get("/api/v1/admin/dashboard", admin, 200);
        assertThat(order(c, p, 10, "COD").getResponse().getContentAsString()).contains("SHOP_CLOSED");
        assertThat(get("/api/v1/customer/availability?lat=11.5&lng=71.5", c.token(), 200).get("message").asText()).isEqualTo("SHOP_CLOSED");
        deliver(shopToken, orderId, get("/api/v1/customer/orders/" + orderId, c.token(), 200).get("deliveryCode").asText());

        json(post("/api/v1/admin/validity"), admin, "{\"validUntil\":\"" + today.plusMonths(3) + "\"}", 200);
        get("/api/v1/admin/dashboard", ownerToken, 200);
        assertThat(order(c, p, 10, "COD").getResponse().getStatus()).isEqualTo(201);
        assertThat(get("/api/v1/admin/validity/history", admin, 200)).hasSize(3);
    }

    @Test
    void ownerIsWarnedSevenDaysBefore() throws Exception {
        String admin = token(user("ADMIN", mobile(), null), "ADMIN", null);
        LocalDate today = LocalDate.now(ZoneId.of("Asia/Kolkata"));
        for (int days : new int[]{8, 7}) {
            json(post("/api/v1/admin/validity"), admin, "{\"validUntil\":\"" + today.plusDays(days) + "\"}", 200);
            validity.warn();
        }
        assertThat(db.sql("SELECT title FROM notifications WHERE user_id = ? AND type = 'PAYMENT_APP_PLAN'").param(ownerId).query(String.class).list())
                .containsExactly("App plan ends in 7 days");
    }
}
