package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

class NotificationTests extends IntegrationTestBase {
    @Test
    void notificationsInGroups() throws Exception {
        for (String[] n : new String[][]{{"NEW_ORDER", "a"}, {"LOW_STOCK", "b"}, {"BATCH_REQUEST", "c"}, {"COMPLAINT", "d"}, {"RATING", "e"}, {"REFUND_DONE", "f"}})
            db.sql("INSERT INTO notifications (user_id, type, title, body) VALUES (?,?,?,'')").params(ownerId, n[0], n[1]).update();
        JsonNode g = get("/api/v1/me/notifications/groups", ownerToken, 200);
        assertThat(g.findValuesAsText("group")).containsExactly("ORDERS", "PROBLEMS", "STOCK", "PAYMENTS", "RATINGS");
        assertThat(g.get(2).get("unread").asInt()).isEqualTo(2);
        assertThat(g.get(2).get("title").asText()).isEqualTo("c");
        assertThat(get("/api/v1/me/notifications?group=STOCK", ownerToken, 200).get("items").findValuesAsText("title")).containsExactly("c", "b");
        json(post("/api/v1/me/notifications/read?group=STOCK"), ownerToken, null, 204);
        assertThat(get("/api/v1/me/notifications", ownerToken, 200).get("unread").asInt()).isEqualTo(4);
        json(post("/api/v1/me/notifications/read"), ownerToken, null, 204);
        assertThat(get("/api/v1/me/notifications/groups", ownerToken, 200).findValuesAsText("unread")).containsOnly("0");
    }
}
