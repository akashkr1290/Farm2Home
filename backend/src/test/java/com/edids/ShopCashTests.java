package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

/** The owner's cash that is with a shop. */
class ShopCashTests extends IntegrationTestBase {
    private static final String MINE = "/api/v1/retailer/cash";
    private long product, shop;
    private String shopToken, pin, admin;
    private double lat;

    @BeforeEach
    void shopWithEggs() throws Exception {
        pin = pincode();
        lat = 26 + ThreadLocalRandom.current().nextDouble(1, 40);
        product = product("Cash", 10);
        batch(product, 500, LocalDate.now().plusDays(10));
        shop = retailer(pin, lat, 88.5);
        stockShop(shop, product, 300);
        shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        admin = "/api/v1/admin/cash/shops/" + shop;
    }

    private JsonNode sell(int eggs, String mode) throws Exception {
        return json(post("/api/v1/retailer/counter-sales").header("Idempotency-Key", UUID.randomUUID().toString()), shopToken,
                "{\"items\":[{\"productId\":%d,\"saleUnit\":\"PIECE\",\"unitCount\":%d}],\"expectedTotal\":%d,\"payMode\":\"%s\"}"
                        .formatted(product, eggs, eggs * 10, mode), 201);
    }

    private JsonNode give(String key, int amount, String mode, int expect) throws Exception {
        return json(post(MINE + "/handovers").header("Idempotency-Key", key), shopToken,
                "{\"amount\":%d,\"mode\":\"%s\",\"reference\":\"R1\"}".formatted(amount, mode), expect);
    }

    private JsonNode decide(long id, String body, int expect) throws Exception {
        return json(post("/api/v1/admin/cash/handovers/" + id + "/decide"), ownerToken, body, expect);
    }

    private int balance() throws Exception { return get(MINE, shopToken, 200).get("balance").asInt(); }

    @Test
    void onlyCashSalesAreOwedAndACancelledSaleIsTakenBack() throws Exception {
        sell(20, "CASH");
        sell(5, "UPI");
        JsonNode wrong = sell(3, "CASH");
        assertThat(balance()).isEqualTo(230);
        json(post("/api/v1/retailer/counter-sales/" + wrong.get("id").asLong() + "/cancel"), shopToken, "{\"reason\":\"Wrong\"}", 200);

        Customer c = customer(pin, lat, 88.5);
        JsonNode o = om.readTree(order(c, product, 10, "COD").getResponse().getContentAsString());
        deliver(shopToken, o.get("id").asLong(), o.get("deliveryCode").asText());
        String collect = "/api/v1/retailer/orders/" + o.get("id").asLong() + "/cod-collection";
        int total = o.get("grandTotal").asInt();
        json(post(collect), shopToken, "{\"amount\":%d,\"mode\":\"CASH\"}".formatted(total), 200);
        assertThat(balance()).isEqualTo(200 + total);

        JsonNode rows = get(admin + "/entries", ownerToken, 200);
        assertThat(rows.findValuesAsText("type")).containsExactly("DELIVERY", "COUNTER_CANCELLED", "COUNTER", "COUNTER");
        assertThat(rows.get(0).get("left").asInt()).isEqualTo(200 + total);
        assertThat(rows.get(1).get("left").asInt()).isEqualTo(200);
    }

    @Test
    void theOwnerConfirmsAllOrLessOrNothing() throws Exception {
        sell(50, "CASH");
        JsonNode h = give("a", 300, "CASH", 201);
        assertThat(give("a", 300, "CASH", 201).get("id")).isEqualTo(h.get("id"));
        assertThat(balance()).isEqualTo(500); // not counted before the owner has it
        assertThat(give("b", 201, "CASH", 422).get("code").asText()).isEqualTo("MORE_THAN_CASH");

        long id = h.get("id").asLong();
        assertThat(upload(MINE + "/handovers/" + id + "/photo", shopToken, JPEG)).isEqualTo(200);
        json(post("/api/v1/admin/cash/handovers/" + id + "/decide"), shopToken, "{\"received\":true}", 403);
        decide(id, "{\"received\":true,\"amount\":301}", 400);
        JsonNode done = decide(id, "{\"received\":true,\"amount\":280,\"note\":\"One note missing\"}", 200);
        assertThat(done.get("hasPhoto").asBoolean()).isTrue();
        assertThat(done.get("amount").asInt()).isEqualTo(300);
        assertThat(done.get("receivedAmount").asInt()).isEqualTo(280);
        assertThat(balance()).isEqualTo(220);
        decide(id, "{\"received\":false}", 409);

        decide(give("c", 220, "UPI", 201).get("id").asLong(), "{\"received\":false}", 200);
        assertThat(balance()).isEqualTo(220);

        json(post(admin + "/received").header("Idempotency-Key", "d"), ownerToken, "{\"amount\":120,\"mode\":\"CASH\"}", 201);
        json(post(admin + "/received").header("Idempotency-Key", "d"), ownerToken, "{\"amount\":120,\"mode\":\"CASH\"}", 201);
        assertThat(balance()).isEqualTo(100);

        JsonNode all = get("/api/v1/admin/cash", ownerToken, 200);
        assertThat(all.get("total").asInt()).isGreaterThanOrEqualTo(100);
        assertThat(all.get("shops").findValuesAsText("retailerId")).contains("" + shop);
        assertThat(get("/api/v1/admin/dashboard", ownerToken, 200).get("shopCash").has("total")).isTrue();
        get("/api/v1/admin/cash", shopToken, 403);
    }

    @Test
    void cashGoesBackWithTheVehicle() throws Exception {
        sell(40, "CASH");
        JsonNode d = json(post("/api/v1/admin/dispatches"), ownerToken,
                "{\"retailerId\":%d,\"lines\":[{\"productId\":%d,\"qty\":30}]}".formatted(shop, product), 201);
        long id = d.get("id").asLong();
        String url = "/api/v1/retailer/dispatches/" + id + "/receive";
        String body = "{\"items\":[{\"itemId\":%d,\"receivedQty\":30,\"damagedQty\":0}],\"cash\":%d}";
        long item = d.get("items").get(0).get("id").asLong();
        json(post(url), shopToken, body.formatted(item, 401), 422);
        assertThat(available(shop, product)).isEqualTo(260); // nothing was saved
        json(post(url), shopToken, body.formatted(item, 400), 200);
        JsonNode cash = get("/api/v1/admin/dispatches/" + id, ownerToken, 200).get("cash");
        assertThat(cash.get("status").asText()).isEqualTo("SENT");
        assertThat(cash.get("amount").asInt()).isEqualTo(400);
        decide(cash.get("id").asLong(), "{\"received\":true}", 200);
        assertThat(balance()).isZero();
        assertThat(get(MINE + "/entries", shopToken, 200).get(0).get("refNo")).isEqualTo(d.get("dispatchNo"));
    }

    @Test
    void theShopsCutOfEverySale() throws Exception {
        String adminToken = token(user("ADMIN", mobile(), null), "ADMIN", null), cut = admin + "/cut";
        sell(10, "CASH"); // before a cut is set
        assertThat(get(cut, ownerToken, 200).has("kind")).isFalse();
        json(put(cut), ownerToken, "{\"kind\":\"PERCENT\",\"rate\":5}", 403);
        json(put(cut), adminToken, "{\"kind\":\"PERCENT\",\"rate\":101}", 400);
        json(put(cut), adminToken, "{\"kind\":\"PERCENT\",\"rate\":5}", 200);
        sell(20, "UPI"); // 10.00
        JsonNode wrong = sell(20, "CASH");
        json(post("/api/v1/retailer/counter-sales/" + wrong.get("id").asLong() + "/cancel"), shopToken, "{\"reason\":\"Wrong\"}", 200);
        json(put(cut), adminToken, "{\"kind\":\"PIECE\",\"rate\":0.25}", 200);
        Customer c = customer(pin, lat, 88.5);
        JsonNode o = om.readTree(order(c, product, 10, "COD").getResponse().getContentAsString());
        deliver(shopToken, o.get("id").asLong(), o.get("deliveryCode").asText()); // 2.50
        json(put(cut), adminToken, "{\"kind\":\"TRAY\",\"rate\":6}", 200);
        sell(45, "CASH"); // 9.00
        assertThat(get(MINE + "/cut", shopToken, 200).get("due").asDouble()).isEqualTo(21.5);

        json(post(cut + "/paid").header("Idempotency-Key", "a"), ownerToken, "{\"amount\":22,\"mode\":\"CASH\"}", 422);
        for (int i = 0; i < 2; i++)
            assertThat(json(post(cut + "/paid").header("Idempotency-Key", "a"), ownerToken, "{\"amount\":20,\"mode\":\"CASH\"}", 201)
                    .get("due").asDouble()).isEqualTo(1.5);
        assertThat(get(MINE + "/entries?account=CUT", shopToken, 200).findValuesAsText("type"))
                .containsExactly("PAID", "COUNTER", "DELIVERY", "COUNTER_CANCELLED", "COUNTER", "COUNTER");
    }
}
