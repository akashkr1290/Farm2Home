package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** The shop cancels a customer's order before it goes out. */
class ShopCancelTests extends IntegrationTestBase {
    private static final double LAT = 24.88, LNG = 85.54;
    private long product, shop, orderId;
    private String shopToken;
    private Customer customer;

    @BeforeEach
    void order() throws Exception {
        String pin = pincode();
        double lat = LAT + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40);
        product = product("Cancel", 6);
        batch(product, 100, LocalDate.now().plusDays(10));
        shop = retailer(pin, lat, LNG);
        stockShop(shop, product, 100);
        shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        customer = customer(pin, lat, LNG);
        orderId = om.readTree(order(customer, product, 10, "COD").getResponse().getContentAsString()).get("id").asLong();
    }

    private JsonNode cancel(String token, String body, int status) throws Exception {
        return json(post("/api/v1/retailer/orders/" + orderId + "/cancel"), token, body, status);
    }

    private int blocked() {
        return db.sql("SELECT SUM(blocked_qty) FROM retailer_inventory WHERE retailer_id = ?").param(shop).query(Integer.class).single();
    }

    @Test
    void cancellingGivesTheEggsBackAndTellsCustomerAndOwner() throws Exception {
        cancel(shopToken, "{\"reason\":\"OTHER\"}", 400);
        cancel(shopToken, "{}", 400);
        JsonNode o = cancel(shopToken, "{\"reason\":\"SHOP_CLOSING\"}", 200);
        assertThat(o.get("status").asText()).isEqualTo("CANCELLED");
        assertThat(o.get("cancelReason").asText()).isEqualTo("Shop is closing");
        assertThat(o.has("deliveryCode")).isFalse();
        assertThat(available(shop, product)).isEqualTo(100);
        assertThat(blocked()).isZero();
        for (long u : new long[]{customer.id(), ownerId})
            assertThat(db.sql("SELECT COUNT(*) FROM notifications WHERE user_id = ? AND ref_type = 'ORDER' AND ref_id = ? AND body LIKE '%Shop is closing%'")
                    .params(u, orderId).query(Integer.class).single()).isEqualTo(1);
        cancel(shopToken, "{\"reason\":\"SHOP_CLOSING\"}", 409);
    }

    @Test
    void brokenEggsAreNotSoldAgain() throws Exception {
        cancel(shopToken, "{\"reason\":\"EGGS_BROKEN\"}", 200);
        assertThat(available(shop, product)).isEqualTo(90);
        assertThat(blocked()).isEqualTo(10);
    }

    @Test
    void onlyTheShopOfTheOrderAndOnlyBeforeItGoesOut() throws Exception {
        long other = retailer(pincode(), 10, 70);
        cancel(token(user("RETAILER", mobile(), other), "RETAILER", other), "{\"reason\":\"SHOP_CLOSING\"}", 404);
        json(post("/api/v1/retailer/orders/" + orderId + "/accept"), shopToken, null, 200);
        for (String s : new String[]{"PREPARING", "OUT_FOR_DELIVERY"})
            json(post("/api/v1/retailer/orders/" + orderId + "/status"), shopToken, "{\"status\":\"%s\"}".formatted(s), 200);
        cancel(shopToken, "{\"reason\":\"SHOP_CLOSING\"}", 409);
    }
}
