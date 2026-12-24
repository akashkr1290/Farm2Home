package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.time.ZoneId;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** Headline numbers, daily bars and shop rows of the reports, and the owner's view of the stock in the shops. */
class ReportViewTests extends IntegrationTestBase {
    @Test
    void numbersOfAShopAfterADeliveryACounterSaleARatingAndAProblem() throws Exception {
        String pin = pincode();
        long p = product("Report", 10);
        batch(p, 500, LocalDate.now().plusDays(10));
        long shop = retailer(pin, 16.5, 72.5);
        stockShop(shop, p, 100);
        String t = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        Customer c = customer(pin, 16.5, 72.5);
        JsonNode o = om.readTree(order(c, p, 30, "COD").getResponse().getContentAsString());
        long orderId = o.get("id").asLong();
        deliver(t, orderId, get("/api/v1/customer/orders/" + orderId, c.token(), 200).get("deliveryCode").asText());
        json(post("/api/v1/retailer/counter-sales").header("Idempotency-Key", "1"), t,
                "{\"items\":[{\"productId\":" + p + ",\"saleUnit\":\"PIECE\",\"unitCount\":20}],\"discount\":20,\"expectedTotal\":180,\"payMode\":\"UPI\"}", 201);
        json(post("/api/v1/customer/orders/" + orderId + "/rating"), c.token(), "{\"rating\":2,\"remarks\":\"late\"}", 200);
        upload("/api/v1/customer/orders/" + orderId + "/complaint-photo", c.token(), JPEG);
        json(post("/api/v1/customer/orders/" + orderId + "/complaint"), c.token(), "{\"productId\":" + p + ",\"problem\":\"BROKEN\",\"eggQty\":2,\"description\":\"2 broken\"}", 201);

        LocalDate today = LocalDate.now(ZoneId.of("Asia/Kolkata"));
        String range = "?from=" + today.minusDays(6) + "&to=" + today + "&retailerId=" + shop;
        double delivered = o.get("grandTotal").asDouble();
        JsonNode sales = get("/api/v1/admin/reports/view/sales" + range, ownerToken, 200);
        assertThat(sales.get("tiles").get(0).get("value").asDouble()).isEqualTo(delivered + 180);
        assertThat(sales.get("tiles").get(2).get("value").asDouble()).isEqualTo(180);
        assertThat(sales.get("days")).hasSize(7);
        assertThat(sales.get("days").get(6).get("value").asDouble()).isEqualTo(delivered + 180);
        assertThat(sales.get("rows")).hasSize(1);
        JsonNode overview = get("/api/v1/admin/reports/overview" + range, ownerToken, 200);
        assertThat(overview.findValuesAsText("topic")).containsExactly("sales", "delivery", "ratings", "problems", "stock", "wastage", "payments", "areas");
        assertThat(overview.get(2).get("tile").get("value").asInt()).isEqualTo(2);
        assertThat(overview.get(4).get("tile").get("value").asInt()).isEqualTo(50);
        assertThat(get("/api/v1/retailer/reports/overview" + range, t, 200)).hasSize(7);
        get("/api/v1/retailer/reports/view/areas" + range, t, 404);
        for (String type : new String[]{"sales", "counter", "cod", "dispatch", "stock", "wastage", "demand", "delivery-performance", "batch-trace", "ratings", "problems"})
            get("/api/v1/admin/reports/" + type + range, ownerToken, 200);
        assertThat(get("/api/v1/admin/reports/stock" + range, ownerToken, 200).get(0).get("sold").asInt()).isEqualTo(50);

        assertThat(get("/api/v1/retailer/complaints/summary", t, 200).get("problems").get(0).get("name").asText()).isEqualTo("BROKEN");
        assertThat(get("/api/v1/retailer/complaints?stage=NEW", t, 200)).hasSize(1);
        assertThat(get("/api/v1/retailer/complaints?stage=DONE", t, 200)).isEmpty();
        get("/api/v1/admin/complaints/summary", ownerToken, 200);

        JsonNode d = get("/api/v1/admin/dashboard", ownerToken, 200);
        assertThat(d.get("salesToday").get("counter").asDouble()).isGreaterThanOrEqualTo(180);
        assertThat(d.get("attention").get("problems").asInt()).isPositive();
        for (JsonNode r : get("/api/v1/admin/inventory/retailers", ownerToken, 200))
            if (r.get("retailerId").asLong() == shop && r.get("productId").asLong() == p) {
                assertThat(r.get("available").asInt()).isEqualTo(50);
                assertThat(r.get("low").asBoolean()).isTrue();
            }
        assertThat(get("/api/v1/admin/inventory/shop-batches", ownerToken, 200)).isNotEmpty();
    }
}
