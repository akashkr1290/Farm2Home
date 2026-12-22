package com.edids;

import com.edids.common.ApiException;
import com.edids.geo.PlaceSearch;
import com.fasterxml.jackson.databind.JsonNode;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;

import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class GeoTests extends IntegrationTestBase {

    @Test
    void mapSettingsNeedLoginAndKeepTheTilePattern() throws Exception {
        get("/api/v1/geo/config", null, 401);
        JsonNode c = get("/api/v1/geo/config", ownerToken, 200);
        assertThat(c.get("tileUrl").asText()).endsWith("/{z}/{x}/{y}.png");
        assertThat(c.get("attribution").asText()).contains("OpenStreetMap");
        get("/api/v1/geo/search?q=ab", ownerToken, 400);
    }

    @Test
    void pinCodeSearchIsCachedAndFailureIsReported() throws Exception {
        List<String> calls = new CopyOnWriteArrayList<>();
        HttpServer s = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        s.createContext("/", x -> {
            calls.add(x.getRequestHeaders().getFirst("User-Agent") + " " + x.getRequestURI());
            byte[] b = "[{\"display_name\":\"805110, Nawada\",\"lat\":\"24.88\",\"lon\":\"85.54\"}]".getBytes(StandardCharsets.UTF_8);
            x.getResponseHeaders().add("Content-Type", "application/json");
            x.sendResponseHeaders(200, b.length);
            x.getResponseBody().write(b);
            x.close();
        });
        s.start();
        String url = "http://127.0.0.1:" + s.getAddress().getPort();
        PlaceSearch search = new PlaceSearch(url, "Farm2Home/test", 24.5, 85.5);
        try {
            assertThat(search.find(" 805110 ")).containsExactly(new PlaceSearch.Place("805110, Nawada", 24.88, 85.54));
            search.find("805110");
            search.find("Hisua  Bazar");
        } finally {
            s.stop(0);
        }
        assertThat(calls).hasSize(2);
        assertThat(calls.get(0)).startsWith("Farm2Home/test /search?postalcode=805110&countrycodes=in");
        assertThat(calls.get(1)).contains("q=hisua%20bazar", "viewbox=84.5,25.5,86.5,23.5");
        assertThatThrownBy(() -> search.find("Rajauli")).isInstanceOf(ApiException.class);
    }
}
