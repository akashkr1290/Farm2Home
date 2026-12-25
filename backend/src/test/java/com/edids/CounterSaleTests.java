package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.time.LocalDate;
import java.time.ZoneId;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.Executors;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** Sales at the shop's counter use the same eggs as the online orders. */
class CounterSaleTests extends IntegrationTestBase {
    private static final String URL = "/api/v1/retailer/counter-sales";

    private static MockHttpServletRequestBuilder sale(String key) { return post(URL).header("Idempotency-Key", key); }

    private static String body(long product, int units, String discount, String total) {
        return """
                {"items":[{"productId":%d,"saleUnit":"PIECE","unitCount":%d}],"discount":%s,"expectedTotal":%s,"payMode":"CASH","buyerName":"Party"}"""
                .formatted(product, units, discount, total);
    }

    @Test
    void saleTakesTheStockOnceAndACancelledSaleGivesItBack() throws Exception {
        long p = product("Counter", 7);
        batch(p, 60, LocalDate.now().plusDays(5));
        batch(p, 60, LocalDate.now().plusDays(9));
        long shop = retailer(pincode(), 12.5, 72.5), other = retailer(pincode(), 13.5, 72.5);
        stockShop(shop, p, 100);
        String t = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        String key = UUID.randomUUID().toString();

        json(sale(key), t, body(p, 80, "60", "560"), 409); // the total must include the discount
        json(sale(key), t, body(p, 80, "600", "0"), 400);
        JsonNode s = json(sale(key), t, body(p, 80, "60", "500"), 201);
        assertThat(json(sale(key), t, body(p, 80, "60", "500"), 201).get("id")).isEqualTo(s.get("id"));
        assertThat(available(shop, p)).isEqualTo(20);
        assertThat(s.get("left").get(0).get("available").asInt()).isEqualTo(20);
        assertThat(s.get("left").get(0).get("low").asBoolean()).isTrue();
        json(sale("k2"), t, body(p, 21, "0", "147"), 409);
        assertThat(db.sql("SELECT title FROM notifications WHERE user_id = ? AND type = 'PAYMENT_DISCOUNT'").param(ownerId).query(String.class).list()).hasSize(1);

        String today = LocalDate.now(ZoneId.of("Asia/Kolkata")).toString(), range = "?from=" + today + "&to=" + today;
        assertThat(get(URL + range, t, 200)).hasSize(1);
        assertThat(get("/api/v1/admin/counter-sales" + range + "&retailerId=" + shop, ownerToken, 200).get(0).get("discount").asInt()).isEqualTo(60);

        String cancel = URL + "/" + s.get("id").asLong() + "/cancel";
        json(post(cancel), token(user("RETAILER", mobile(), other), "RETAILER", other), "{\"reason\":\"x\"}", 404);
        assertThat(json(post(cancel), t, "{\"reason\":\"Wrong count\"}", 200).get("status").asText()).isEqualTo("CANCELLED");
        json(post(cancel), t, "{\"reason\":\"again\"}", 409);
        assertThat(available(shop, p)).isEqualTo(100);
    }

    @Test
    void bulkOrderNeedsTheBuyer() throws Exception {
        long p = product("Bulk", 7);
        batch(p, 400, LocalDate.now().plusDays(5));
        long shop = retailer(pincode(), 11.5, 72.5);
        stockShop(shop, p, 400);
        String t = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        String bulk = body(p, 350, "100", "2350").replace("\"payMode\"", "\"bulk\":true,\"payMode\"");
        json(sale("b1"), t, bulk, 400);
        JsonNode s = json(sale("b1"), t, bulk.replace("\"buyerName\"", "\"buyerMobile\":\"9812345610\",\"buyerName\""), 201);
        assertThat(s.get("bulk").asBoolean()).isTrue();
        assertThat(available(shop, p)).isEqualTo(50);
        assertThat(json(sale("b2"), t, body(p, 1, "0", "7"), 201).get("bulk").asBoolean()).isFalse();
    }

    @Test
    void counterAndOnlineTogetherNeverSellMoreThanTheStock() throws Exception {
        String pin = pincode();
        long p = product("Race", 7);
        batch(p, 100, LocalDate.now().plusDays(10));
        long shop = retailer(pin, 14.5, 72.5);
        stockShop(shop, p, 100);
        String t = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        Customer c = customer(pin, 14.5, 72.5);
        try (var pool = Executors.newFixedThreadPool(8)) {
            var jobs = new java.util.ArrayList<Callable<Integer>>();
            for (int i = 0; i < 8; i++) {
                String key = "r" + i;
                jobs.add(() -> mvc.perform(sale(key).header("Authorization", "Bearer " + t).contentType("application/json")
                        .content(body(p, 20, "0", "140"))).andReturn().getResponse().getStatus());
                jobs.add(() -> order(c, p, 20, "COD").getResponse().getStatus());
            }
            int ok = 0;
            for (var f : pool.invokeAll(jobs)) if (f.get() == 201) ok++;
            assertThat(ok).isEqualTo(5);
        }
        assertThat(available(shop, p)).isZero();
    }
}
