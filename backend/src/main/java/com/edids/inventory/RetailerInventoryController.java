package com.edids.inventory;

import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/v1/retailer/inventory")
public class RetailerInventoryController {
    private final InventoryService inv;
    private final InventoryQueries q;

    public RetailerInventoryController(InventoryService inv, InventoryQueries q) { this.inv = inv; this.q = q; }

    @GetMapping
    public List<InventoryQueries.ShopBatch> mine() { return q.shopBatches(AuthUser.current().requireRetailer()); }

    @PostMapping("/wastage")
    public ResponseEntity<Void> wastage(@Valid @RequestBody InventoryService.WastageReq r) {
        AuthUser u = AuthUser.current();
        inv.wastage(u.requireRetailer(), r, u.id());
        return ResponseEntity.noContent().build();
    }
}
