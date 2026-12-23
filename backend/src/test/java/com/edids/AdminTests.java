package com.edids;

import com.edids.auth.OwnerBootstrap;
import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.crypto.password.PasswordEncoder;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

class AdminTests extends IntegrationTestBase {
    @Autowired PasswordEncoder encoder;
    private String admin;

    @BeforeEach
    void setup() { admin = token(user("ADMIN", mobile(), null), "ADMIN", null); }

    private int login(String mobile, String role, String password) throws Exception {
        return mvc.perform(post("/api/v1/auth/login").contentType("application/json")
                .content("{\"mobile\":\"%s\",\"role\":\"%s\",\"password\":\"%s\"}".formatted(mobile, role, password))).andReturn().getResponse().getStatus();
    }

    @Test
    void technicalControlsAreOnlyForTheAdmin() throws Exception {
        String staff = token(user("FARM_STAFF", mobile(), null), "FARM_STAFF", null);
        for (String path : new String[]{"/api/v1/admin/accounts", "/api/v1/admin/system", "/api/v1/admin/audit-logs"}) {
            get(path, admin, 200);
            get(path, ownerToken, 403);
            get(path, staff, 403);
            get(path, null, 401);
        }
        // the admin can also do the owner's work, but staff cannot
        get("/api/v1/admin/dashboard", admin, 200);
        get("/api/v1/admin/dashboard", staff, 403);
        get("/api/v1/admin/products", admin, 200);
        product("Admin egg", 6);
        assertThat(get("/api/v1/admin/system", admin, 200).get("payments").asBoolean()).isTrue();
    }

    @Test
    void ownerChangesPricesButNotOrderRules() throws Exception {
        JsonNode own = get("/api/v1/admin/settings", ownerToken, 200);
        assertThat(own.has("delivery_charge")).isTrue();
        assertThat(own.has("customer_cancel_until")).isFalse();
        assertThat(get("/api/v1/admin/settings", admin, 200).has("customer_cancel_until")).isTrue();
        String charge = own.get("delivery_charge").asText();
        json(put("/api/v1/admin/settings"), ownerToken, "{\"delivery_charge\":\"%s\"}".formatted(charge), 200);
        json(put("/api/v1/admin/settings"), ownerToken, "{\"customer_cancel_until\":\"CONFIRMED\"}", 400);
        json(put("/api/v1/admin/settings"), admin, "{\"customer_cancel_until\":\"PREPARING\"}", 200);
    }

    @Test
    void adminManagesOwnerAndStaffLogins() throws Exception {
        String m = mobile();
        String body = "{\"role\":\"%s\",\"fullName\":\"Ramesh\",\"mobile\":\"%s\",\"password\":\"first-pass-1\"}";
        long id = json(post("/api/v1/admin/accounts"), admin, body.formatted("FARM_STAFF", m), 201).get("id").asLong();
        json(post("/api/v1/admin/accounts"), admin, body.formatted("FARM_STAFF", m), 409);
        json(post("/api/v1/admin/accounts"), admin, body.formatted("ADMIN", mobile()), 400);
        assertThat(login(m, "FARM_STAFF", "first-pass-1")).isEqualTo(200);
        json(post("/api/v1/admin/accounts/" + id + "/password"), admin, "{\"password\":\"second-pass-2\"}", 204);
        assertThat(login(m, "FARM_STAFF", "first-pass-1")).isEqualTo(401);
        assertThat(login(m, "FARM_STAFF", "second-pass-2")).isEqualTo(200);
        json(post("/api/v1/admin/accounts/" + id + "/disable"), admin, null, 200);
        assertThat(login(m, "FARM_STAFF", "second-pass-2")).isEqualTo(403);
        json(post("/api/v1/admin/accounts/" + id + "/enable"), admin, null, 200);
        assertThat(login(m, "FARM_STAFF", "second-pass-2")).isEqualTo(200);
        // admin and customer logins cannot be changed here
        long other = user("ADMIN", mobile(), null), customer = user("CUSTOMER", mobile(), null);
        for (long x : new long[]{other, customer}) json(post("/api/v1/admin/accounts/" + x + "/password"), admin, "{\"password\":\"second-pass-2\"}", 404);
    }

    @Test
    void newShopGetsItsLoginAndTheOwnerCanResetIt() throws Exception {
        String m = mobile();
        String body = """
                {"shopName":"Hisua Egg Shop","contactPerson":"Ravi","contactMobile":"%s","address":"Bazar","latitude":70.1,"longitude":10.1,
                 "serviceRadiusKm":3,"openingTime":"07:00:00","closingTime":"21:00:00","loginPassword":"%s"}""";
        json(post("/api/v1/admin/retailers"), ownerToken, body.formatted(m, "short"), 400);
        JsonNode shop = json(post("/api/v1/admin/retailers"), ownerToken, body.formatted(m, "shop-pass-1"), 201);
        assertThat(shop.get("pincode").asText()).isEmpty();
        assertThat(login(m, "RETAILER", "shop-pass-1")).isEqualTo(200);
        long id = shop.get("id").asLong(), user = get("/api/v1/admin/retailers/" + id + "/users", ownerToken, 200).get(0).get("id").asLong();
        String reset = "/api/v1/admin/retailers/%d/users/%d/password", pass = "{\"password\":\"shop-pass-2\"}";
        json(post(reset.formatted(id, user)), ownerToken, pass, 204);
        assertThat(login(m, "RETAILER", "shop-pass-2")).isEqualTo(200);
        json(post(reset.formatted(id, ownerId)), ownerToken, pass, 404); // only logins of this shop
        assertThat(db.sql("SELECT COUNT(*) FROM audit_logs WHERE CONCAT(COALESCE(new_value,''), COALESCE(old_value,'')) LIKE '%shop-pass%'")
                .query(Integer.class).single()).isZero();
    }

    @Test
    void firstAdminHasNoPasswordUntilItIsSetByEmail() {
        db.sql("UPDATE users SET role = 'OWNER' WHERE role = 'ADMIN'").update();
        String m = mobile();
        new OwnerBootstrap(db, encoder, "", "", "", "", m, "admin" + m + "@example.com").run(null);
        new OwnerBootstrap(db, encoder, "", "", "", "", mobile(), "second" + m + "@example.com").run(null);
        assertThat(db.sql("SELECT mobile FROM users WHERE role = 'ADMIN' AND password_hash IS NULL").query(String.class).list()).containsExactly(m);
    }
}
