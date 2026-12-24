package com.edids.catalog;

import com.edids.photo.PhotoService;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Duration;
import java.util.List;

/** Catalog without login so the app can show products before sign-in. */
@RestController
@RequestMapping("/api/v1/public")
public class PublicController {
    private final CatalogService catalog;
    private final PhotoService photos;

    public PublicController(CatalogService catalog, PhotoService photos) { this.catalog = catalog; this.photos = photos; }

    @GetMapping("/products")
    public ResponseEntity<List<CatalogService.Product>> products() {
        return ResponseEntity.ok().cacheControl(CacheControl.maxAge(Duration.ofMinutes(5)).cachePublic()).body(catalog.list(true));
    }

    @GetMapping("/pictures/{name}")
    public ResponseEntity<byte[]> picture(@PathVariable String name) {
        PhotoService.Photo p = photos.picture(name);
        return ResponseEntity.ok().contentType(p.type()).cacheControl(CacheControl.maxAge(Duration.ofDays(365)).cachePublic().immutable()).body(p.bytes());
    }
}
