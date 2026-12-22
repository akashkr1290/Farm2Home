package com.edids.geo;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/** Map settings and place search for choosing a shop or delivery location without standing there. */
@RestController
@RequestMapping("/api/v1/geo")
public class GeoController {
    private static final String OSM_TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";

    private final PlaceSearch search;
    private final MapConfig config;

    public GeoController(PlaceSearch search,
                         @Value("${edids.geo.tile-url}") String tileUrl,
                         @Value("${edids.geo.attribution}") String attribution,
                         @Value("${edids.geo.center-latitude}") double latitude,
                         @Value("${edids.geo.center-longitude}") double longitude) {
        this.search = search;
        this.config = new MapConfig(tileUrl.isBlank() ? OSM_TILES : tileUrl, attribution, latitude, longitude);
    }

    public record MapConfig(String tileUrl, String attribution, double centerLatitude, double centerLongitude) {}

    /** Served by the backend so the map provider can be changed without a new APK. */
    @GetMapping("/config")
    public MapConfig config() { return config; }

    @GetMapping("/search")
    public List<PlaceSearch.Place> search(@RequestParam String q) { return search.find(q); }
}
