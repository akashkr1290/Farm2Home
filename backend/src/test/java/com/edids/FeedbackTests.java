package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

class FeedbackTests extends IntegrationTestBase {
    @Test
    void oneRatingAfterDelivery() throws Exception {
        String pin = pincode();
        double lat = 25 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40);
        long product = product("Rated", 6);
        batch(product, 100, LocalDate.now().plusDays(10));
        long shop = retailer(pin, lat, 87.5);
        stockShop(shop, product, 100);
        String shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        Customer c = customer(pin, lat, 87.5);
        JsonNode o = om.readTree(order(c, product, 10, "COD").getResponse().getContentAsString());
        long id = o.get("id").asLong();
        String url = "/api/v1/customer/orders/" + id + "/rating";

        // the customer sees when to expect the eggs: the end of "30-60 min"
        assertThat(java.time.Duration.between(java.time.LocalDateTime.parse(o.get("confirmedAt").asText()),
                java.time.LocalDateTime.parse(o.get("expectedAt").asText())).toMinutes()).isEqualTo(60);
        json(post(url), c.token(), "{\"rating\":5}", 409);
        deliver(shopToken, id, o.get("deliveryCode").asText());
        json(post(url), c.token(), "{\"rating\":6}", 400);
        json(post(url), customer(pincode(), 11, 71).token(), "{\"rating\":5}", 404);
        assertThat(json(post(url), c.token(), "{\"rating\":2,\"remarks\":\"Late\"}", 200).get("rating").asInt()).isEqualTo(2);
        json(post(url), c.token(), "{\"rating\":5}", 409);

        JsonNode sum = get("/api/v1/admin/feedback?low=true&retailerId=" + shop, ownerToken, 200);
        assertThat(sum.get("average").asDouble()).isEqualTo(2.0);
        assertThat(sum.get("items").get(0).get("remarks").asText()).isEqualTo("Late");
        assertThat(db.sql("SELECT COUNT(*) FROM notifications WHERE type = 'LOW_RATING' AND ref_id = ?").param(id).query(Integer.class).single()).isPositive();
        get("/api/v1/admin/feedback", shopToken, 403);
        assertThat(get("/api/v1/retailer/orders/" + id, shopToken, 200).has("rating")).isFalse();
    }
}
