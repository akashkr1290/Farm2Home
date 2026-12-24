package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** A shop asks for eggs, the owner answers, and the eggs go out as a dispatch. */
class BatchRequestTests extends IntegrationTestBase {
    private static final String SHOP = "/api/v1/retailer/batch-requests", OWNER = "/api/v1/admin/batch-requests/";
    private long product, shop;
    private String shopToken;

    @BeforeEach
    void setup() throws Exception {
        product = product("Asked", 6);
        batch(product, 100, LocalDate.now().plusDays(10));
        shop = retailer(pincode(), 11, 71);
        shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
    }

    private long ask(int units) throws Exception {
        return json(post(SHOP), shopToken, body(LocalDate.now().plusDays(1), units), 201).get("id").asLong();
    }

    private String body(LocalDate day, int units) {
        return "{\"neededBy\":\"%s\",\"remarks\":\"Before 9 am\",\"items\":[{\"productId\":%d,\"units\":%d}]}".formatted(day, product, units);
    }

    private String dispatchBody(long requestId, int qty) {
        return "{\"retailerId\":%d,\"requestId\":%d,\"lines\":[{\"productId\":%d,\"qty\":%d}]}".formatted(shop, requestId, product, qty);
    }

    private String status(long id) throws Exception { return get(SHOP + "/" + id, shopToken, 200).get("status").asText(); }

    @Test
    void ownerChangesTheQuantityAndTheRequestFollowsItsDispatch() throws Exception {
        long id = ask(20);
        JsonNode q = get(OWNER + id, ownerToken, 200);
        assertThat(q.get("status").asText()).isEqualTo("PENDING");
        assertThat(q.at("/items/0/farmAvailableUnits").asInt()).isEqualTo(100);
        json(post("/api/v1/admin/dispatches"), ownerToken, dispatchBody(id, 15), 409); // not accepted yet

        q = json(post(OWNER + id + "/accept"), ownerToken, "{\"items\":[{\"productId\":%d,\"units\":15}]}".formatted(product), 200);
        assertThat(q.at("/items/0/requestedUnits").asInt()).isEqualTo(20);
        assertThat(q.at("/items/0/acceptedUnits").asInt()).isEqualTo(15);
        assertThat(available(shop, product)).isZero(); // accepting moves no stock

        long d = json(post("/api/v1/admin/dispatches"), ownerToken, dispatchBody(id, 15), 201).get("id").asLong();
        assertThat(status(id)).isEqualTo("DISPATCHED");
        json(post("/api/v1/admin/dispatches"), ownerToken, dispatchBody(id, 15), 409); // never sent twice

        json(post("/api/v1/admin/dispatches/" + d + "/cancel"), ownerToken, null, 200);
        assertThat(status(id)).isEqualTo("ACCEPTED");
        JsonNode again = json(post("/api/v1/admin/dispatches"), ownerToken, dispatchBody(id, 15), 201);
        json(post("/api/v1/retailer/dispatches/" + again.get("id").asLong() + "/receive"), shopToken,
                "{\"items\":[{\"itemId\":%d,\"receivedQty\":15}]}".formatted(again.at("/items/0/id").asLong()), 200);
        q = get(SHOP + "/" + id, shopToken, 200);
        assertThat(q.get("status").asText()).isEqualTo("RECEIVED");
        assertThat(q.get("history").findValuesAsText("status")).containsExactly("PENDING", "ACCEPTED", "DISPATCHED", "RECEIVED");
        assertThat(available(shop, product)).isEqualTo(15);
    }

    @Test
    void rejectAndTakeBackEndARequest() throws Exception {
        long id = ask(5);
        json(post(OWNER + id + "/reject"), ownerToken, "{\"reason\":\"\"}", 400);
        json(post(OWNER + id + "/reject"), ownerToken, "{\"reason\":\"No eggs this week\"}", 200);
        assertThat(get(SHOP + "/" + id, shopToken, 200).get("ownerNote").asText()).isEqualTo("No eggs this week");
        json(post(OWNER + id + "/accept"), ownerToken, "{}", 409);
        long second = ask(5);
        json(post(SHOP + "/" + second + "/withdraw"), shopToken, null, 200);
        json(post(OWNER + second + "/accept"), ownerToken, "{}", 409);
    }

    @Test
    void wrongInputAndOtherRolesAreRefused() throws Exception {
        json(post(SHOP), shopToken, body(LocalDate.now().minusDays(3), 5), 400);
        json(post(SHOP), shopToken, body(LocalDate.now().plusDays(1), 0), 400);
        long id = ask(5);
        json(post(OWNER + id + "/accept"), ownerToken, "{\"items\":[{\"productId\":%d,\"units\":0}]}".formatted(product), 400);
        String staff = token(user("FARM_STAFF", mobile(), null), "FARM_STAFF", null);
        get(OWNER + id, staff, 200);
        json(post(OWNER + id + "/accept"), staff, "{}", 403);
        long other = retailer(pincode(), 12, 72);
        get(SHOP + "/" + id, token(user("RETAILER", mobile(), other), "RETAILER", other), 404);
    }
}
