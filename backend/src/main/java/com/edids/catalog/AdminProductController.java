package com.edids.catalog;

import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/admin/products")
public class AdminProductController {
    private final CatalogService catalog;

    public AdminProductController(CatalogService catalog) { this.catalog = catalog; }

    @GetMapping
    public List<CatalogService.Product> list() { return catalog.list(false); }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasRole('OWNER')")
    public CatalogService.Product create(@Valid @RequestBody CatalogService.ProductReq r) {
        return catalog.create(r, AuthUser.current().id());
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasRole('OWNER')")
    public CatalogService.Product update(@PathVariable long id, @Valid @RequestBody CatalogService.ProductReq r) {
        return catalog.update(id, r, AuthUser.current().id());
    }

    /** Only the admin chooses the pictures that customers see. */
    @PostMapping(value = "/{id}/picture", consumes = "image/*")
    @PreAuthorize("hasRole('ADMIN')")
    public CatalogService.Product picture(@PathVariable long id, @RequestBody byte[] picture) {
        return catalog.setPicture(id, picture, AuthUser.current().id());
    }

    @DeleteMapping("/{id}/picture")
    @PreAuthorize("hasRole('ADMIN')")
    public CatalogService.Product removePicture(@PathVariable long id) {
        return catalog.setPicture(id, null, AuthUser.current().id());
    }

    @PostMapping("/{id}/prices")
    @PreAuthorize("hasRole('OWNER')")
    public CatalogService.Product price(@PathVariable long id, @Valid @RequestBody CatalogService.PriceReq r) {
        return catalog.setPrice(id, r.price(), AuthUser.current().id());
    }

    @GetMapping("/{id}/prices")
    public List<Map<String, Object>> history(@PathVariable long id) { return catalog.priceHistory(id); }
}
