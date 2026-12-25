package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** The eggs of a collection day: which shop got how many. */
class BatchDayTests extends IntegrationTestBase {
    private static final String URL = "/api/v1/admin/batches/days";

    @Test
    void dayThenShopThenEachDelivery() throws Exception {
        LocalDate day = LocalDate.now().minusDays(1); // the day batch() uses
        long p = product("Day", 7), q = product("Day2", 7);
        batch(p, 200, LocalDate.now().plusDays(9));
        batch(p, 100, LocalDate.now().plusDays(12));
        batch(q, 50, LocalDate.now().plusDays(9));
        long a = retailer(pincode(), 12.5, 73.5), b = retailer(pincode(), 13.5, 73.5);
        stockShop(a, p, 220); // from both batches
        JsonNode open = json(post("/api/v1/admin/dispatches"), ownerToken, "{\"retailerId\":%d,\"lines\":[{\"productId\":%d,\"qty\":30},{\"productId\":%d,\"qty\":20}]}".formatted(a, p, q), 201);
        json(post("/api/v1/admin/dispatches"), ownerToken, "{\"retailerId\":%d,\"draft\":true,\"lines\":[{\"productId\":%d,\"qty\":10}]}".formatted(b, p), 201);
        JsonNode gone = json(post("/api/v1/admin/dispatches"), ownerToken, "{\"retailerId\":%d,\"lines\":[{\"productId\":%d,\"qty\":10}]}".formatted(b, p), 201);
        json(post("/api/v1/admin/dispatches/" + gone.get("id").asLong() + "/cancel"), ownerToken, null, 200);

        JsonNode row = find(get(URL + "?from=" + day, ownerToken, 200), "productId", p);
        assertThat(row.get("day").asText()).isEqualTo(day.toString());
        assertThat(row.get("collected").asInt()).isEqualTo(300);
        assertThat(row.get("sent").asInt()).isEqualTo(250);
        assertThat(row.get("atFarm").asInt()).isEqualTo(50);
        assertThat(get(URL + "?status=ACTIVE&from=" + day.plusDays(2), ownerToken, 200)).isEmpty();

        JsonNode shops = get(URL + "/" + day + "/shops", ownerToken, 200);
        int mine = 0;
        for (JsonNode s : shops) {
            assertThat(s.get("retailerId").asLong()).isNotEqualTo(b); // a draft and a cancelled dispatch are not sent
            if (s.get("retailerId").asLong() == a) mine += s.get("sent").asInt();
        }
        assertThat(mine).isEqualTo(270);

        JsonNode sent = get(URL + "/" + day + "/shops/" + a, ownerToken, 200);
        assertThat(sent).hasSize(3);
        assertThat(sent.get(0).get("dispatchId")).isEqualTo(open.get("id"));
        assertThat(sent.get(0).hasNonNull("received")).isFalse();
        assertThat(sent.get(2).get("received").asInt()).isEqualTo(220);
        assertThat(get("/api/v1/admin/batches?day=" + day + "&productId=" + p, ownerToken, 200)).hasSize(2);
        get(URL, token(user("RETAILER", mobile(), a), "RETAILER", a), 403);
    }

    private static JsonNode find(JsonNode list, String key, long value) {
        for (JsonNode n : list) if (n.get(key).asLong() == value) return n;
        throw new AssertionError(key + " " + value + " is missing");
    }
}
