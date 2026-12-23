package com.edids;

import com.edids.common.ApiException;
import com.edids.geo.GoogleMaps;
import com.edids.geo.PlaceSearch;
import com.edids.geo.VillageList;
import com.fasterxml.jackson.databind.JsonNode;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;

import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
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
        get("/api/v1/geo/search?q=12", ownerToken, 400);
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

    @Test
    void deliveryAreaIsTheCircleAroundTheShop() throws Exception {
        retailer("", 74.0, 20.0); // 5 km
        assertThat(get("/api/v1/geo/service?lat=74.03&lng=20.0", ownerToken, 200).get("available").asBoolean()).isTrue();
        assertThat(get("/api/v1/geo/service?lat=74.06&lng=20.0", ownerToken, 200).get("available").asBoolean()).isFalse();
        get("/api/v1/geo/address?lat=74.0&lng=20.0", ownerToken, 404); // no Google keys
    }

    @Test
    void googleSearchPlaceAndAddress() throws Exception {
        List<String> calls = new CopyOnWriteArrayList<>();
        HttpServer s = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        s.createContext("/", x -> {
            String path = x.getRequestURI().getPath();
            calls.add(x.getRequestMethod() + " " + x.getRequestURI() + " " + x.getRequestHeaders().getFirst("X-Goog-Api-Key") + " "
                    + new String(x.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
            String parts = "[{\"%1$s\":\"Hisua\",\"types\":[\"locality\",\"political\"]},{\"%1$s\":\"805 103\",\"types\":[\"postal_code\"]}]";
            String json = path.endsWith(":autocomplete")
                    ? "{\"suggestions\":[{\"placePrediction\":{\"placeId\":\"abc123\",\"structuredFormat\":{\"mainText\":{\"text\":\"Hisua\"},\"secondaryText\":{\"text\":\"Bihar\"}}}}]}"
                    : path.startsWith("/v1/places/")
                    ? "{\"location\":{\"latitude\":24.83,\"longitude\":85.41},\"formattedAddress\":\"Hisua, Bihar\",\"addressComponents\":" + parts.formatted("longText") + "}"
                    : x.getRequestURI().getQuery().contains("latlng=1.0")
                    ? "{\"status\":\"REQUEST_DENIED\",\"results\":[]}"
                    : "{\"status\":\"OK\",\"results\":[{\"formatted_address\":\"Hisua, Bihar\",\"address_components\":" + parts.formatted("long_name") + "}]}";
            byte[] b = json.getBytes(StandardCharsets.UTF_8);
            x.getResponseHeaders().add("Content-Type", "application/json");
            x.sendResponseHeaders(200, b.length);
            x.getResponseBody().write(b);
            x.close();
        });
        s.start();
        String url = "http://127.0.0.1:" + s.getAddress().getPort();
        GoogleMaps g = new GoogleMaps("srv", "web", url, url, 24.88, 85.54);
        try {
            assertThat(g.suggest("his", "s1", "en")).containsExactly(new GoogleMaps.Suggestion("abc123", "Hisua", "Bihar"));
            assertThat(g.place("abc123", "s1", "hi")).isEqualTo(new GoogleMaps.Spot("Hisua", "Hisua, Bihar", "805103", 24.83, 85.41));
            assertThat(g.at(24.8, 85.4, "hi")).isEqualTo(new GoogleMaps.Spot("Hisua", "Hisua, Bihar", "805103", 24.8, 85.4));
            assertThatThrownBy(() -> g.at(1.0, 2.0, "hi")).isInstanceOf(ApiException.class);
        } finally {
            s.stop(0);
        }
        assertThat(calls.get(0)).startsWith("POST /v1/places:autocomplete srv ").contains("\"sessionToken\":\"s1\"", "\"input\":\"his\"");
        assertThat(calls.get(1)).startsWith("GET /v1/places/abc123?languageCode=hi&sessionToken=s1 srv");
        assertThat(calls.get(2)).contains("latlng=24.8%2C85.4", "key=srv");
        assertThat(new GoogleMaps("srv", "", url, url, 0, 0).enabled()).isFalse();
    }

    @Test
    void villagesAreFoundInHindiEnglishAndOtherSpellings() throws Exception {
        VillageList list = new VillageList();
        String[][] same = {{"Hisua", "hisua", "his", "हिसुआ", "Hisuaa", "hisua bazar", "hisua nawada bihar"},
                {"Warisaliganj", "warisaliganj", "Waris Ali Ganj", "Varisaliganj", "वारिसलीगंज", "warsaliganj"},
                {"Kawakol", "kawakol", "kauwakol", "kauakol kawakol", "कौआकोल"},
                {"Pakribarawan", "pakribarawan", "pakri barawan", "pakribarama", "पकरीबरावां"},
                {"Jehanabad", "jehanabad", "jahanabad", "जहानाबाद"},
                {"Makhdumpur", "makhdumpur", "makdumpur", "मखदुमपुर"},
                {"Nawada", "nawada", "nawadah", "नवादा"}, {"Rajauli", "rajouli", "रजौली"}, {"Ghosi", "ghoshi", "घोसी"},
                {"Kashi Chak", "kashichak", "काशीचक"}, {"Sirdala", "sirdalla", "सिरदला"}, {"Kako", "kako", "काको"},
                {"Hulasganj", "hulasganj", "हुलासगंज"}, {"Nardiganj", "nardiganj", "नारदीगंज"}, {"Gobindpur", "govindpur", "गोविंदपुर"}};
        List<String> wrong = new ArrayList<>();
        for (String[] s : same) for (int i = 1; i < s.length; i++) {
            var found = list.find(s[i]);
            if (found.isEmpty() || !found.getFirst().name().equals(s[0])) wrong.add(s[i] + " -> " + found.stream().limit(3).map(VillageList.Village::name).toList());
        }
        assertThat(wrong).isEmpty();
        assertThat(list.find("rampur makhdumpur")).isNotEmpty().allMatch(v -> v.block().equals("Makhdumpur"));
        assertThat(list.find("x")).isEmpty();
        assertThat(list.find("805110")).isEmpty();
    }

    @Test
    void everyVillageOfTheListIsFoundByItsOwnName() throws Exception {
        VillageList list = new VillageList();
        List<String> lines;
        try (var in = getClass().getResourceAsStream("/geo/villages.csv")) {
            lines = new String(in.readAllBytes(), StandardCharsets.UTF_8).lines().filter(l -> !l.startsWith("#")).toList();
        }
        assertThat(lines).hasSizeGreaterThan(2500);
        List<String> missed = lines.stream().filter(l -> {
            String[] c = l.split(",", -1);
            return list.find(c[0] + " " + c[1] + " " + c[5]).stream()
                    .noneMatch(v -> v.latitude() == Double.parseDouble(c[3]) && v.longitude() == Double.parseDouble(c[4]));
        }).toList();
        assertThat(missed).isEmpty();
        JsonNode r = get("/api/v1/geo/villages?q=hisu", ownerToken, 200);
        assertThat(r.get(0).get("name").asText()).isEqualTo("Hisua");
        assertThat(r.get(0).get("area").asText()).isEqualTo("Hisua block, Nawada");
        assertThat(get("/api/v1/geo/search?q=Hisua", ownerToken, 200).get(0).get("latitude").asDouble()).isBetween(24.8, 24.9);
        assertThat(r.get(0).get("rough").asBoolean()).isFalse();
        JsonNode rough = get("/api/v1/geo/villages?q=dhewdha", ownerToken, 200).get(0);
        assertThat(rough.get("area").asText()).isEqualTo("PIN 805132, Nawada");
        assertThat(rough.get("rough").asBoolean()).isTrue();
        get("/api/v1/geo/villages?q=hisu", null, 401);
    }
}
