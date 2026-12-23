package com.edids.geo;

import com.edids.common.ApiException;
import com.edids.order.AssignmentService;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/** Map settings and place search for choosing a shop or delivery location without standing there. */
@RestController
@RequestMapping("/api/v1/geo")
public class GeoController {
    private static final String OSM_TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";

    private final PlaceSearch search;
    private final VillageList villages;
    private final GoogleMaps google;
    private final AssignmentService shops;
    private final MapConfig config;

    public GeoController(PlaceSearch search, VillageList villages, GoogleMaps google, AssignmentService shops,
                         @Value("${edids.geo.tile-url}") String tileUrl,
                         @Value("${edids.geo.attribution}") String attribution,
                         @Value("${edids.geo.center-latitude}") double latitude,
                         @Value("${edids.geo.center-longitude}") double longitude) {
        this.search = search; this.villages = villages; this.google = google; this.shops = shops;
        this.config = new MapConfig(tileUrl.isBlank() ? OSM_TILES : tileUrl, attribution, latitude, longitude, google.webKey());
    }

    public record MapConfig(String tileUrl, String attribution, double centerLatitude, double centerLongitude,
                            String googleWebKey) {}

    /** Served by the backend so the map provider can be changed without a new APK. */
    @GetMapping("/config")
    public MapConfig config() { return config; }

    /** A place in the search list. OpenStreetMap gives the point at once; Google only after {@link #place}. [rough]: not the exact place. */
    public record Found(String id, String name, String area, Double latitude, Double longitude, boolean rough) {}

    /** [google] is sent by apps that can draw a Google map; the others get places that may be shown on OpenStreetMap. */
    @GetMapping("/search")
    public List<Found> search(@RequestParam String q, @RequestParam(defaultValue = "false") boolean google,
                              @RequestParam(required = false) String session,
                              @RequestParam(defaultValue = "hi") String lang) {
        if (!google || !this.google.enabled()) {
            return villagesThenMap(q);
        }
        String text = q.strip();
        if (text.length() < 3 || text.length() > 100) throw ApiException.badRequest("Enter a PIN code, village or town");
        return this.google.suggest(text, session, language(lang)).stream().map(s -> new Found(s.id(), s.name(), s.area(), null, null, false)).toList();
    }

    /** Our own village list, free to search on every letter. */
    @GetMapping("/villages")
    public List<Found> villages(@RequestParam String q) {
        if (q.length() > 100) throw ApiException.badRequest("Enter a village or town");
        return villages.find(q).stream().map(v -> new Found(null, v.name(), v.area(), v.latitude(), v.longitude(), v.rough())).toList();
    }

    private List<Found> villagesThenMap(String q) {
        List<Found> out = new ArrayList<>(villages(q));
        if (villages.knows(q)) return out;
        try {
            for (var p : search.find(q)) out.add(new Found(null, p.name(), null, p.latitude(), p.longitude(), false));
        } catch (ApiException e) {
            if (out.isEmpty()) throw e; // our own villages are still useful
        }
        return out;
    }

    @GetMapping("/places/{id}")
    public GoogleMaps.Spot place(@PathVariable String id, @RequestParam(required = false) String session,
                                 @RequestParam(defaultValue = "hi") String lang) {
        needGoogle();
        if (!id.matches("[A-Za-z0-9_-]{5,300}")) throw ApiException.badRequest("Invalid place");
        return google.place(id, session, language(lang));
    }

    /** Village and PIN code of a point. */
    @GetMapping("/address")
    public GoogleMaps.Spot address(@RequestParam double lat, @RequestParam double lng, @RequestParam(defaultValue = "hi") String lang) {
        needGoogle();
        return google.at(lat, lng, language(lang));
    }

    /** Whether any shop delivers to this point, shown while the pin is moved. */
    @GetMapping("/service")
    public Map<String, Object> service(@RequestParam double lat, @RequestParam double lng) {
        return Map.of("available", !shops.eligible(lat, lng, false).isEmpty());
    }

    private void needGoogle() { if (!google.enabled()) throw ApiException.notFound("Address search"); }

    private static String language(String l) { return "en".equals(l) ? "en" : "hi"; }
}
