package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.time.ZoneId;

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

        long unrated = retailer(pincode(), lat, 88.5);
        LocalDate today = LocalDate.now(ZoneId.of("Asia/Kolkata"));
        String days = "from=" + today + "&to=" + today, before = "from=" + today.minusDays(9) + "&to=" + today.minusDays(3);
        JsonNode mine = shop(get("/api/v1/admin/feedback/shops?" + days, ownerToken, 200), shop);
        assertThat(mine.get("average").asDouble()).isEqualTo(2.0);
        assertThat(mine.get("lowCount").asInt()).isEqualTo(1);
        assertThat(shop(get("/api/v1/admin/feedback/shops?" + days, ownerToken, 200), unrated).get("count").asInt()).isZero();
        assertThat(shop(get("/api/v1/admin/feedback/shops?" + before, ownerToken, 200), shop).get("count").asInt()).isZero();
        JsonNode all = get("/api/v1/admin/feedback?retailerId=" + shop + "&" + days, ownerToken, 200);
        assertThat(all.get("stars")).hasSize(1);
        assertThat(all.get("stars").get(0).get("rating").asInt()).isEqualTo(2);
        assertThat(get("/api/v1/admin/feedback?retailerId=" + shop + "&" + before, ownerToken, 200).get("items")).isEmpty();
        get("/api/v1/admin/feedback/shops?" + days, shopToken, 403);
        assertThat(get("/api/v1/retailer/orders/" + id, shopToken, 200).has("rating")).isFalse();
    }

    private static JsonNode shop(JsonNode list, long id) {
        for (JsonNode n : list) if (n.get("retailerId").asLong() == id) return n;
        throw new AssertionError("Shop " + id + " is missing");
    }
}
