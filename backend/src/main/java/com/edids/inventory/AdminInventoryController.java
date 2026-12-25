package com.edids.inventory;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/admin")
public class AdminInventoryController {
    private final InventoryService inv;
    private final InventoryQueries q;

    public AdminInventoryController(InventoryService inv, InventoryQueries q) { this.inv = inv; this.q = q; }

    @PostMapping("/batches")
    @ResponseStatus(HttpStatus.CREATED)
    public InventoryService.Batch addBatch(@Valid @RequestBody InventoryService.BatchReq r) {
        return inv.addBatch(r, AuthUser.current().id());
    }

    @GetMapping("/batches")
    public List<InventoryService.Batch> batches(@RequestParam(required = false) Long productId,
                                                @RequestParam(required = false) String status,
                                                @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate day) {
        return inv.batches(productId, status, day);
    }

    /** Batches by collection day. */
    @GetMapping("/batches/days")
    public List<InventoryQueries.DayRow> batchDays(@RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                   @RequestParam(required = false) String status) {
        return q.batchDays(from, status);
    }

    @GetMapping("/batches/days/{day}/shops")
    public List<InventoryQueries.DayShopRow> batchDayShops(@PathVariable @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate day) {
        return q.batchDayShops(day);
    }

    @GetMapping("/batches/days/{day}/shops/{retailerId}")
    public List<InventoryQueries.DayDelivery> batchDayDeliveries(@PathVariable @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate day,
                                                                 @PathVariable long retailerId) {
        return q.batchDayDeliveries(day, retailerId);
    }

    @GetMapping("/batches/{id}")
    public InventoryService.Batch batch(@PathVariable long id) { return inv.batch(id); }

    @GetMapping("/inventory/farm")
    public List<Map<String, Object>> farm() { return q.farmSummary(); }

    @GetMapping("/inventory/retailers")
    public List<InventoryQueries.StockRow> retailers() { return q.retailerMatrix(); }

    @GetMapping("/inventory/shop-batches")
    public List<InventoryQueries.ShopBatchRow> shopBatches() { return q.shopBatchesByDate(); }

    @GetMapping("/inventory/retailers/{retailerId}")
    public List<InventoryQueries.ShopBatch> retailer(@PathVariable long retailerId) { return q.shopBatches(retailerId); }

    @PostMapping("/inventory/block")
    public ResponseEntity<Void> block(@Valid @RequestBody InventoryService.StockChangeReq r) {
        inv.block(r, AuthUser.current().id());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/inventory/unblock")
    @PreAuthorize("hasRole('OWNER')")
    public ResponseEntity<Void> unblock(@Valid @RequestBody InventoryService.StockChangeReq r) {
        inv.unblock(r, AuthUser.current().id());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/inventory/write-off")
    @PreAuthorize("hasRole('OWNER')")
    public ResponseEntity<Void> writeOff(@Valid @RequestBody InventoryService.StockChangeReq r) {
        inv.writeOffBlocked(r, AuthUser.current().id());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/inventory/adjust")
    @PreAuthorize("hasRole('OWNER')")
    public ResponseEntity<Void> adjust(@Valid @RequestBody InventoryService.AdjustReq r) {
        inv.adjust(r, AuthUser.current().id());
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/stock-transactions")
    public List<Map<String, Object>> ledger(@RequestParam(required = false) String type,
                                            @RequestParam(required = false) Long retailerId,
                                            @RequestParam(required = false) Long batchId,
                                            @RequestParam(required = false) Integer page,
                                            @RequestParam(required = false) Integer size) {
        int l = Page.limit(size);
        return q.ledger(type, retailerId, batchId, l, Page.offset(page, l));
    }
}
