package com.edids.catalog;

import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Duration;
import java.util.List;

/** Catalog without login so the app can show products before sign-in. */
@RestController
@RequestMapping("/api/v1/public")
public class PublicController {
    private final CatalogService catalog;

    public PublicController(CatalogService catalog) { this.catalog = catalog; }

    @GetMapping("/products")
    public ResponseEntity<List<CatalogService.Product>> products() {
        return ResponseEntity.ok().cacheControl(CacheControl.maxAge(Duration.ofMinutes(5)).cachePublic()).body(catalog.list(true));
    }
}
