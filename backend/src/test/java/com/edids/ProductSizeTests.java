package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;

import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

class ProductSizeTests extends IntegrationTestBase {
    private static final String ALL = """
            {"saleUnit":"PIECE","price":9.25},{"saleUnit":"PACK_6","price":54},{"saleUnit":"PACK_12","price":106},{"saleUnit":"TRAY_30","price":260}""";
    private final double lat = 27 + ThreadLocalRandom.current().nextDouble(1, 40);
    private long product;
    private long shop;
    private Customer c;

    @BeforeEach
    void shopWith25Eggs() throws Exception {
        String pin = pincode();
        product = json(post("/api/v1/admin/products"), ownerToken, body("Desi-" + UUID.randomUUID(), ALL), 201).get("id").asLong();
        batch(product, 200, LocalDate.now().plusDays(10));
        shop = retailer(pin, lat, 87.5);
        stockShop(shop, product, 25);
        c = customer(pin, lat, 87.5);
    }

    private static String body(String name, String sizes) { return "{\"name\":\"%s\",\"sizes\":[%s]}".formatted(name, sizes); }

    private JsonNode offer() throws Exception {
        return find(get("/api/v1/customer/availability?addressId=" + c.addressId(), c.token(), 200).get("products"), "productId", product);
    }

    private static JsonNode find(JsonNode list, String key, long id) {
        for (JsonNode n : list) if (n.get(key).asLong() == id) return n;
        throw new AssertionError(key + " " + id + " not in " + list);
    }

    private String item(String unit, int count) {
        return "{\"productId\":%d,%s\"unitCount\":%d}".formatted(product, unit == null ? "" : "\"saleUnit\":\"" + unit + "\",", count);
    }

    private JsonNode place(int expect, String... items) throws Exception {
        return json(post("/api/v1/customer/orders").header("Idempotency-Key", UUID.randomUUID().toString()).contentType(MediaType.APPLICATION_JSON),
                c.token(), "{\"addressId\":%d,\"paymentMethod\":\"COD\",\"items\":[%s]}".formatted(c.addressId(), String.join(",", items)), expect);
    }

    @Test
    void allSizesShareTheSameEggs() throws Exception {
        JsonNode p = offer();
        assertThat(p.get("availableEggs").asInt()).isEqualTo(25);
        assertThat(p.get("sizes").findValuesAsText("saleUnit")).containsExactly("PIECE", "PACK_6", "PACK_12", "TRAY_30");
        assertThat(p.get("saleUnit").asText()).isEqualTo("TRAY_30"); // main size, for older apps
        assertThat(p.get("availableUnits").asInt()).isZero();

        JsonNode e = place(409, item("TRAY_30", 1));
        assertThat(e.get("code").asText()).isEqualTo("INSUFFICIENT_STOCK");
        assertThat(place(409, item(null, 1)).get("code").asText()).isEqualTo("INSUFFICIENT_STOCK"); // older app
        place(409, item("PACK_12", 2), item("PIECE", 2)); // 26 eggs
        assertThat(offer().get("availableEggs").asInt()).isEqualTo(25);

        JsonNode o = place(201, item("PACK_12", 1), item("PACK_6", 1), item("PIECE", 7));
        assertThat(o.get("itemsTotal").asDouble()).isEqualTo(106 + 54 + 7 * 9.25);
        assertThat(o.get("items").findValuesAsText("saleUnit")).containsExactly("PACK_12", "PACK_6", "PIECE");
        assertThat(o.get("items").get(0).get("eggQty").asInt()).isEqualTo(12);
        assertThat(offer().get("availableEggs").asInt()).isZero();
        assertThat(get("/api/v1/customer/orders", c.token(), 200).toString()).contains("(pack of 12)", "(pack of 6)", "7 x Desi-");

        json(post("/api/v1/customer/orders/" + o.get("id").asLong() + "/cancel"), c.token(), "{\"reason\":\"Changed my mind\"}", 200);
        assertThat(offer().get("availableEggs").asInt()).isEqualTo(25);
    }

    @Test
    void movingAnOrderNeedsTheEggsOfAllItsSizes() throws Exception {
        long small = retailer(pincode(), lat + 0.02, 87.5);
        stockShop(small, product, 12);
        long order = place(201, item("PACK_12", 1), item("PACK_6", 1)).get("id").asLong();
        String url = "/api/v1/admin/orders/" + order;
        JsonNode shops = get(url + "/eligible-retailers", ownerToken, 200);
        assertThat(find(shops, "retailerId", small).get("hasStock").asBoolean()).isFalse();
        String move = "{\"retailerId\":%d,\"reason\":\"Shop is closed\"}".formatted(small);
        json(post(url + "/reassign"), ownerToken, move, 409);
        stockShop(small, product, 6);
        json(post(url + "/reassign"), ownerToken, move, 200);
        assertThat(offer().get("availableEggs").asInt()).isEqualTo(25);
    }

    @Test
    void ownerChangesSizesAndPrices() throws Exception {
        String url = "/api/v1/admin/products/" + product, name = "Desi-" + UUID.randomUUID();
        JsonNode p = json(put(url), ownerToken, body(name, "{\"saleUnit\":\"PIECE\",\"price\":10},{\"saleUnit\":\"PACK_6\",\"price\":54}"), 200);
        assertThat(p.get("sizes")).hasSize(2);
        assertThat(p.get("saleUnit").asText()).isEqualTo("PACK_6"); // the tray is no longer sold
        assertThat(p.get("currentPrice").asInt()).isEqualTo(54);
        assertThat(get(url + "/prices", ownerToken, 200)).hasSize(5); // 4 first prices and the new one for a single egg
        assertThat(place(422, item("TRAY_30", 1)).get("code").asText()).isEqualTo("SIZE_NOT_SOLD");

        json(put(url), ownerToken, body(name, ""), 400);
        json(put(url), ownerToken, body(name, "{\"saleUnit\":\"PIECE\",\"price\":10},{\"saleUnit\":\"PIECE\",\"price\":11}"), 400);
        json(put(url), ownerToken, body(name, "{\"saleUnit\":\"PIECE\",\"price\":0}"), 400);

        // an older owner app knows only the main size and must not remove the others
        p = json(put(url), ownerToken, "{\"name\":\"%s\",\"saleUnit\":\"PACK_6\",\"price\":60}".formatted(name), 200);
        assertThat(p.get("sizes")).hasSize(2);
        assertThat(p.get("currentPrice").asInt()).isEqualTo(60);
        p = json(post(url + "/prices"), ownerToken, "{\"price\":61}", 200);
        assertThat(p.get("sizes").get(1).get("price").asInt()).isEqualTo(61);
    }
}
