package com.edids.inventory;

import com.edids.catalog.BaseUnit;
import com.edids.common.ApiException;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * Two-level, batch-wise inventory with an insert-only ledger (SRS 3.4, 4.4, BR-01..BR-14).
 * Every public mutating method must run inside a caller transaction; rows are locked with SELECT ... FOR UPDATE
 * in a fixed order (product, best-before, id) so concurrent orders queue instead of overselling.
 */
@Service
public class InventoryService {
    private final JdbcClient db;

    public InventoryService(JdbcClient db) { this.db = db; }

    // ------------------------------------------------------------------ DTOs
    public record BatchReq(@NotNull Long productId,
                           @NotNull @Positive @Max(50_000_000) Integer quantity,
                           @NotNull LocalDate collectionDate,
                           LocalDate packingDate,
                           @NotNull LocalDate bestBeforeDate,
                           @Size(max = 300) String remarks) {}

    public record Batch(long id, String batchCode, long productId, String productName, LocalDate collectionDate,
                        LocalDate packingDate, LocalDate bestBeforeDate, int initialQty, String status,
                        int farmOnHand, int farmBlocked, int farmInTransit, BaseUnit baseUnit) {}

    public record FarmRow(long id, long batchId, long productId, int onHandQty, int blockedQty, int inTransitQty) {
        int available() { return onHandQty - blockedQty; }
    }

    public record ShopRow(long id, long retailerId, long batchId, long productId, LocalDate bestBeforeDate,
                          int onHandQty, int reservedQty, int blockedQty) {
        int available() { return onHandQty - reservedQty - blockedQty; }
    }

    /** One FEFO slice of an order line: how many eggs come from which retailer_inventory row. */
    public record Allocation(long retailerInventoryId, long batchId, long productId, int qty) {}

    public record Ref(String type, Long id) {
        public static Ref of(String type, long id) { return new Ref(type, id); }
        public static final Ref NONE = new Ref(null, null);
    }

    /** "30 eggs", or "1.5 kg" for an item sold by weight. */
    public String qtyText(long productId, int qty) {
        return db.sql("SELECT base_unit FROM products WHERE id = ?").param(productId).query(BaseUnit.class).single().text(qty);
    }

    // ------------------------------------------------------------------ batches / farm
    @Transactional
    public Batch addBatch(BatchReq r, long userId) {
        LocalDate today = LocalDate.now();
        if (r.collectionDate().isAfter(today)) throw ApiException.badRequest("Collection date cannot be in the future");
        if (r.packingDate() != null && (r.packingDate().isBefore(r.collectionDate()) || r.packingDate().isAfter(today)))
            throw ApiException.badRequest("Packing date must be between collection date and today");
        if (!r.bestBeforeDate().isAfter(today) || !r.bestBeforeDate().isAfter(r.collectionDate()))
            throw ApiException.badRequest("Best-before date must be after today and after collection date");
        String status = db.sql("SELECT status FROM products WHERE id = ?").param(r.productId()).query(String.class)
                .optional().orElseThrow(() -> ApiException.notFound("Product"));
        if (!"ACTIVE".equals(status)) throw ApiException.unprocessable("PRODUCT_INACTIVE", "Product is inactive");

        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO egg_batches (batch_code, product_id, collection_date, packing_date, best_before_date, initial_qty, remarks, created_by)
                VALUES (CONCAT('TMP-', UUID_SHORT()), ?,?,?,?,?,?,?)""")
                .params(r.productId(), r.collectionDate(), r.packingDate(), r.bestBeforeDate(), r.quantity(), r.remarks(), userId)
                .update(kh);
        long id = kh.getKey().longValue();
        String code = "B-" + r.collectionDate().format(DateTimeFormatter.BASIC_ISO_DATE) + "-P" + r.productId() + "-" + id;
        db.sql("UPDATE egg_batches SET batch_code = ? WHERE id = ?").params(code, id).update();
        db.sql("INSERT INTO farm_inventory (batch_id, product_id, on_hand_qty) VALUES (?,?,?)")
                .params(id, r.productId(), r.quantity()).update();
        FarmRow f = lockFarm(id);
        ledgerFarm("STOCK_IN", f, r.quantity(), Ref.NONE, r.remarks(), userId);
        return batch(id);
    }

    public Batch batch(long id) {
        return db.sql(BATCH_SQL + " WHERE b.id = ?").param(id).query(Batch.class).optional()
                .orElseThrow(() -> ApiException.notFound("Batch"));
    }

    public List<Batch> batches(Long productId, String status, LocalDate day) {
        return db.sql(BATCH_SQL + " WHERE (:p IS NULL OR b.product_id = :p) AND (:s IS NULL OR b.status = :s) AND (:d IS NULL OR b.collection_date = :d) ORDER BY b.best_before_date, b.id")
                .param("p", productId).param("s", status).param("d", day).query(Batch.class).list();
    }

    static final String BATCH_SQL = """
            SELECT b.id, b.batch_code, b.product_id, p.name AS product_name, b.collection_date, b.packing_date,
                   b.best_before_date, b.initial_qty, b.status,
                   f.on_hand_qty AS farm_on_hand, f.blocked_qty AS farm_blocked, f.in_transit_qty AS farm_in_transit, p.base_unit
            FROM egg_batches b JOIN products p ON p.id = b.product_id JOIN farm_inventory f ON f.batch_id = b.id""";

    @Transactional(propagation = Propagation.MANDATORY)
    public FarmRow lockFarm(long batchId) {
        return db.sql("SELECT id, batch_id, product_id, on_hand_qty, blocked_qty, in_transit_qty FROM farm_inventory WHERE batch_id = ? FOR UPDATE")
                .param(batchId).query(FarmRow.class).optional().orElseThrow(() -> ApiException.notFound("Batch"));
    }

    /** FEFO list of farm batches of a product with sellable stock, locked. */
    @Transactional(propagation = Propagation.MANDATORY)
    public List<FarmRow> lockFarmFefo(long productId) {
        return db.sql("""
                SELECT f.id, f.batch_id, f.product_id, f.on_hand_qty, f.blocked_qty, f.in_transit_qty
                FROM farm_inventory f JOIN egg_batches b ON b.id = f.batch_id
                WHERE f.product_id = ? AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE() AND f.on_hand_qty > f.blocked_qty
                ORDER BY b.best_before_date, f.id FOR UPDATE""").param(productId).query(FarmRow.class).list();
    }

    @Transactional(propagation = Propagation.MANDATORY)
    public void farmDispatchOut(long batchId, int qty, Ref ref, long userId) {
        FarmRow f = lockFarm(batchId);
        String bs = db.sql("SELECT IF(status = 'ACTIVE' AND best_before_date > CURDATE(), 'OK', 'NO') FROM egg_batches WHERE id = ?")
                .param(batchId).query(String.class).single();
        if (!"OK".equals(bs)) throw ApiException.conflict("BATCH_NOT_SELLABLE", "Batch " + batchId + " is expired or blocked");
        if (f.available() < qty) throw insufficient("farm", f.productId(), qty, f.available());
        db.sql("UPDATE farm_inventory SET on_hand_qty = on_hand_qty - ?, in_transit_qty = in_transit_qty + ?, version = version + 1 WHERE id = ?")
                .params(qty, qty, f.id()).update();
        ledgerFarm("DISPATCH_OUT", lockFarm(batchId), qty, ref, null, userId);
    }

    @Transactional(propagation = Propagation.MANDATORY)
    public void farmDispatchCancel(long batchId, int qty, Ref ref, long userId) {
        FarmRow f = lockFarm(batchId);
        if (f.inTransitQty() < qty) throw ApiException.conflict("INVALID_STATE", "In-transit quantity mismatch");
        db.sql("UPDATE farm_inventory SET on_hand_qty = on_hand_qty + ?, in_transit_qty = in_transit_qty - ?, version = version + 1 WHERE id = ?")
                .params(qty, qty, f.id()).update();
        ledgerFarm("DISPATCH_CANCEL", lockFarm(batchId), qty, ref, null, userId);
    }

    /** Retailer confirms receipt: in-transit leaves the farm, good eggs enter the shop, the rest is a transit loss. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void receive(long retailerId, long batchId, int dispatched, int received, int lost, Ref ref, long userId) {
        FarmRow f = lockFarm(batchId);
        if (f.inTransitQty() < dispatched) throw ApiException.conflict("INVALID_STATE", "In-transit quantity mismatch");
        db.sql("UPDATE farm_inventory SET in_transit_qty = in_transit_qty - ?, version = version + 1 WHERE id = ?")
                .params(dispatched, f.id()).update();
        if (lost > 0) ledgerFarm("TRANSIT_LOSS", lockFarm(batchId), lost, ref, "Damaged/short on receipt", userId);
        if (received > 0) {
            LocalDate bb = db.sql("SELECT best_before_date FROM egg_batches WHERE id = ?").param(batchId).query(LocalDate.class).single();
            db.sql("""
                    INSERT INTO retailer_inventory (retailer_id, batch_id, product_id, best_before_date, on_hand_qty)
                    VALUES (?,?,?,?,?) ON DUPLICATE KEY UPDATE on_hand_qty = on_hand_qty + VALUES(on_hand_qty), version = version + 1""")
                    .params(retailerId, batchId, f.productId(), bb, received).update();
            ledgerShop("RECEIPT_IN", lockShop(retailerId, batchId), received, ref, null, userId);
        }
    }

    // ------------------------------------------------------------------ retailer stock & orders
    @Transactional(propagation = Propagation.MANDATORY)
    public ShopRow lockShop(long retailerId, long batchId) {
        return db.sql("""
                SELECT id, retailer_id, batch_id, product_id, best_before_date, on_hand_qty, reserved_qty, blocked_qty
                FROM retailer_inventory WHERE retailer_id = ? AND batch_id = ? FOR UPDATE""")
                .params(retailerId, batchId).query(ShopRow.class).optional()
                .orElseThrow(() -> ApiException.notFound("Stock at this shop for batch " + batchId));
    }

    ShopRow lockShopById(long id) {
        return db.sql("""
                SELECT id, retailer_id, batch_id, product_id, best_before_date, on_hand_qty, reserved_qty, blocked_qty
                FROM retailer_inventory WHERE id = ? FOR UPDATE""").param(id).query(ShopRow.class).single();
    }

    /** Sellable stock per product at a shop (no lock) for display and eligibility pre-checks. */
    public Map<Long, Integer> availableByProduct(long retailerId) {
        Map<Long, Integer> m = new java.util.HashMap<>();
        db.sql("""
                SELECT ri.product_id, SUM(ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty)
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id
                WHERE ri.retailer_id = ? AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE()
                GROUP BY ri.product_id""").param(retailerId)
                .query(rs -> { m.put(rs.getLong(1), rs.getInt(2)); });
        return m;
    }

    /** Locks the shop's sellable rows for all requested products and checks every line can be covered. */
    @Transactional(propagation = Propagation.MANDATORY)
    public boolean lockAndCheck(long retailerId, Map<Long, Integer> qtyByProduct) {
        if (qtyByProduct.isEmpty()) return false;
        Map<Long, Integer> avail = new java.util.HashMap<>();
        db.sql("""
                SELECT ri.product_id, (ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty) AS a
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id
                WHERE ri.retailer_id = :r AND ri.product_id IN (:p) AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE()
                ORDER BY ri.product_id, ri.best_before_date, ri.id FOR UPDATE""")
                .param("r", retailerId).param("p", qtyByProduct.keySet())
                .query(rs -> { avail.merge(rs.getLong(1), rs.getInt(2), Integer::sum); });
        return qtyByProduct.entrySet().stream().allMatch(e -> avail.getOrDefault(e.getKey(), 0) >= e.getValue());
    }

    /**
     * Reserve eggs for one order line, FEFO, under row locks. Returns null if the shop cannot cover the full quantity
     * (nothing is changed in that case).
     */
    @Transactional(propagation = Propagation.MANDATORY)
    public List<Allocation> reserve(long retailerId, long productId, int qty, Ref ref, Long userId) {
        List<ShopRow> rows = db.sql("""
                SELECT ri.id, ri.retailer_id, ri.batch_id, ri.product_id, ri.best_before_date, ri.on_hand_qty, ri.reserved_qty, ri.blocked_qty
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id
                WHERE ri.retailer_id = ? AND ri.product_id = ? AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE()
                ORDER BY ri.best_before_date, ri.id FOR UPDATE""").params(retailerId, productId).query(ShopRow.class).list();
        int total = rows.stream().mapToInt(ShopRow::available).sum();
        if (total < qty) return null;
        List<Allocation> out = new ArrayList<>();
        int left = qty;
        for (ShopRow r : rows) {
            if (left == 0) break;
            int take = Math.min(left, r.available());
            if (take <= 0) continue;
            db.sql("UPDATE retailer_inventory SET reserved_qty = reserved_qty + ?, version = version + 1 WHERE id = ?")
                    .params(take, r.id()).update();
            ledgerShop("RESERVE", lockShopById(r.id()), take, ref, null, userId);
            out.add(new Allocation(r.id(), r.batchId(), r.productId(), take));
            left -= take;
        }
        return out;
    }

    /** Order cancelled or delivery failed with eggs intact: reserved -> available. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void release(List<Allocation> allocs, Ref ref, Long userId) {
        for (Allocation a : sorted(allocs)) {
            ShopRow r = lockShopById(a.retailerInventoryId());
            if (r.reservedQty() < a.qty()) throw ApiException.conflict("INVALID_STATE", "Reserved quantity mismatch");
            db.sql("UPDATE retailer_inventory SET reserved_qty = reserved_qty - ?, version = version + 1 WHERE id = ?")
                    .params(a.qty(), r.id()).update();
            ledgerShop("RELEASE", lockShopById(r.id()), a.qty(), ref, null, userId);
        }
    }

    /** Order cancelled because its eggs are broken or missing: reserved -> blocked, so nobody can buy them. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void blockReserved(List<Allocation> allocs, Ref ref, String reason, Long userId) {
        for (Allocation a : sorted(allocs)) {
            ShopRow r = lockShopById(a.retailerInventoryId());
            if (r.reservedQty() < a.qty()) throw ApiException.conflict("INVALID_STATE", "Reserved quantity mismatch");
            db.sql("UPDATE retailer_inventory SET reserved_qty = reserved_qty - ?, blocked_qty = blocked_qty + ?, version = version + 1 WHERE id = ?")
                    .params(a.qty(), a.qty(), r.id()).update();
            ledgerShop("BLOCK", lockShopById(r.id()), a.qty(), ref, reason, userId);
        }
    }

    /** Delivered: reserved eggs leave the shop. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void sell(List<Allocation> allocs, Ref ref, Long userId) {
        for (Allocation a : sorted(allocs)) {
            ShopRow r = lockShopById(a.retailerInventoryId());
            if (r.reservedQty() < a.qty()) throw ApiException.conflict("INVALID_STATE", "Reserved quantity mismatch");
            db.sql("UPDATE retailer_inventory SET reserved_qty = reserved_qty - ?, on_hand_qty = on_hand_qty - ?, version = version + 1 WHERE id = ?")
                    .params(a.qty(), a.qty(), r.id()).update();
            ledgerShop("SALE", lockShopById(r.id()), a.qty(), ref, null, userId);
        }
    }

    /** A wrong counter sale: the eggs go back to the batches they came from. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void takeBack(List<Allocation> allocs, Ref ref, String reason, Long userId) {
        for (Allocation a : sorted(allocs)) {
            ShopRow r = lockShopById(a.retailerInventoryId());
            db.sql("UPDATE retailer_inventory SET on_hand_qty = on_hand_qty + ?, version = version + 1 WHERE id = ?").params(a.qty(), r.id()).update();
            ledgerShop("SALE_RETURN", lockShopById(r.id()), a.qty(), ref, reason, userId);
        }
    }

    /** Free eggs for a solved complaint: they leave the shop as wastage, oldest batch first. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void giveReplacement(long retailerId, long productId, int qty, Ref ref, String reason, long userId) {
        List<Allocation> allocs = reserve(retailerId, productId, qty, ref, userId);
        if (allocs == null) throw ApiException.conflict("INSUFFICIENT_STOCK", "The shop does not have " + qtyText(productId, qty) + " of this item");
        writeOff(allocs, ref, reason, userId);
    }

    /** Delivery failed and eggs broken: reserved -> written off. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void writeOffReserved(List<Allocation> allocs, Ref ref, Long userId) { writeOff(allocs, ref, "Damaged during delivery", userId); }

    private void writeOff(List<Allocation> allocs, Ref ref, String reason, Long userId) {
        for (Allocation a : sorted(allocs)) {
            ShopRow r = lockShopById(a.retailerInventoryId());
            db.sql("UPDATE retailer_inventory SET reserved_qty = reserved_qty - ?, on_hand_qty = on_hand_qty - ?, version = version + 1 WHERE id = ?")
                    .params(a.qty(), a.qty(), r.id()).update();
            ledgerShop("WASTAGE", lockShopById(r.id()), a.qty(), ref, reason, userId);
        }
    }

    // ------------------------------------------------------------------ block / adjust / wastage
    public record StockChangeReq(@NotBlank @Pattern(regexp = "FARM|RETAILER") String locationType,
                                 Long retailerId,
                                 @NotNull Long batchId,
                                 @NotNull @Positive Integer qty,
                                 @NotBlank @Size(max = 200) String reason) {}

    @Transactional
    public void block(StockChangeReq r, long userId) {
        if ("FARM".equals(r.locationType())) {
            FarmRow f = lockFarm(r.batchId());
            if (f.available() < r.qty()) throw insufficient("farm", f.productId(), r.qty(), f.available());
            db.sql("UPDATE farm_inventory SET blocked_qty = blocked_qty + ?, version = version + 1 WHERE id = ?").params(r.qty(), f.id()).update();
            ledgerFarm("BLOCK", lockFarm(r.batchId()), r.qty(), Ref.NONE, r.reason(), userId);
        } else {
            ShopRow s = lockShop(requireRetailer(r), r.batchId());
            if (s.available() < r.qty()) throw ApiException.conflict("INSUFFICIENT_STOCK",
                    "Only " + qtyText(s.productId(), s.available()) + " can be blocked; the rest belongs to open orders");
            db.sql("UPDATE retailer_inventory SET blocked_qty = blocked_qty + ?, version = version + 1 WHERE id = ?").params(r.qty(), s.id()).update();
            ledgerShop("BLOCK", lockShopById(s.id()), r.qty(), Ref.NONE, r.reason(), userId);
        }
    }

    @Transactional
    public void unblock(StockChangeReq r, long userId) {
        String bs = db.sql("SELECT IF(best_before_date > CURDATE(), 'OK', 'EXPIRED') FROM egg_batches WHERE id = ?")
                .param(r.batchId()).query(String.class).optional().orElseThrow(() -> ApiException.notFound("Batch"));
        if (!"OK".equals(bs)) throw ApiException.conflict("BATCH_EXPIRED", "Expired stock cannot be unblocked");
        if ("FARM".equals(r.locationType())) {
            FarmRow f = lockFarm(r.batchId());
            if (f.blockedQty() < r.qty()) throw ApiException.conflict("INVALID_QTY", "Only " + qtyText(f.productId(), f.blockedQty()) + " blocked");
            db.sql("UPDATE farm_inventory SET blocked_qty = blocked_qty - ?, version = version + 1 WHERE id = ?").params(r.qty(), f.id()).update();
            ledgerFarm("UNBLOCK", lockFarm(r.batchId()), r.qty(), Ref.NONE, r.reason(), userId);
        } else {
            ShopRow s = lockShop(requireRetailer(r), r.batchId());
            if (s.blockedQty() < r.qty()) throw ApiException.conflict("INVALID_QTY", "Only " + qtyText(s.productId(), s.blockedQty()) + " blocked");
            db.sql("UPDATE retailer_inventory SET blocked_qty = blocked_qty - ?, version = version + 1 WHERE id = ?").params(r.qty(), s.id()).update();
            ledgerShop("UNBLOCK", lockShopById(s.id()), r.qty(), Ref.NONE, r.reason(), userId);
        }
    }

    /** Remove blocked eggs physically (destroyed / thrown away). */
    @Transactional
    public void writeOffBlocked(StockChangeReq r, long userId) {
        if ("FARM".equals(r.locationType())) {
            FarmRow f = lockFarm(r.batchId());
            if (f.blockedQty() < r.qty()) throw ApiException.conflict("INVALID_QTY", "Only " + qtyText(f.productId(), f.blockedQty()) + " blocked");
            db.sql("UPDATE farm_inventory SET blocked_qty = blocked_qty - ?, on_hand_qty = on_hand_qty - ?, version = version + 1 WHERE id = ?")
                    .params(r.qty(), r.qty(), f.id()).update();
            ledgerFarm("WRITE_OFF", lockFarm(r.batchId()), r.qty(), Ref.NONE, r.reason(), userId);
        } else {
            ShopRow s = lockShop(requireRetailer(r), r.batchId());
            if (s.blockedQty() < r.qty()) throw ApiException.conflict("INVALID_QTY", "Only " + qtyText(s.productId(), s.blockedQty()) + " blocked");
            db.sql("UPDATE retailer_inventory SET blocked_qty = blocked_qty - ?, on_hand_qty = on_hand_qty - ?, version = version + 1 WHERE id = ?")
                    .params(r.qty(), r.qty(), s.id()).update();
            ledgerShop("WRITE_OFF", lockShopById(s.id()), r.qty(), Ref.NONE, r.reason(), userId);
        }
    }

    public record AdjustReq(@NotBlank @Pattern(regexp = "FARM|RETAILER") String locationType, Long retailerId,
                            @NotNull Long batchId, @NotNull Integer delta, @NotBlank @Size(max = 200) String reason) {}

    /** Owner-only count correction (BR-12). Never lets on-hand drop below reserved + blocked. */
    @Transactional
    public void adjust(AdjustReq r, long userId) {
        if (r.delta() == 0) throw ApiException.badRequest("Adjustment cannot be zero");
        int q = Math.abs(r.delta());
        String type = r.delta() > 0 ? "ADJUSTMENT_PLUS" : "ADJUSTMENT_MINUS";
        if ("FARM".equals(r.locationType())) {
            FarmRow f = lockFarm(r.batchId());
            if (r.delta() < 0 && f.available() < q) throw insufficient("farm", f.productId(), q, f.available());
            db.sql("UPDATE farm_inventory SET on_hand_qty = on_hand_qty + ?, version = version + 1 WHERE id = ?").params(r.delta(), f.id()).update();
            ledgerFarm(type, lockFarm(r.batchId()), q, Ref.NONE, r.reason(), userId);
        } else {
            long rid = requireRetailer(r);
            if (r.delta() > 0) {
                LocalDate bb = db.sql("SELECT best_before_date FROM egg_batches WHERE id = ?").param(r.batchId()).query(LocalDate.class)
                        .optional().orElseThrow(() -> ApiException.notFound("Batch"));
                long pid = db.sql("SELECT product_id FROM egg_batches WHERE id = ?").param(r.batchId()).query(Long.class).single();
                db.sql("INSERT IGNORE INTO retailer_inventory (retailer_id, batch_id, product_id, best_before_date) VALUES (?,?,?,?)")
                        .params(rid, r.batchId(), pid, bb).update();
            }
            ShopRow s = lockShop(rid, r.batchId());
            if (r.delta() < 0 && s.available() < q) throw ApiException.conflict("INSUFFICIENT_STOCK", "Only " + qtyText(s.productId(), s.available()) + " free");
            db.sql("UPDATE retailer_inventory SET on_hand_qty = on_hand_qty + ?, version = version + 1 WHERE id = ?").params(r.delta(), s.id()).update();
            ledgerShop(type, lockShopById(s.id()), q, Ref.NONE, r.reason(), userId);
        }
    }

    public record WastageReq(@NotNull Long batchId, @NotNull @Positive Integer qty, @NotBlank @Size(max = 200) String reason) {}

    /** Retailer records broken/wasted eggs at the shop (FR-015). */
    @Transactional
    public void wastage(long retailerId, WastageReq r, long userId) {
        ShopRow s = lockShop(retailerId, r.batchId());
        if (s.available() < r.qty()) throw ApiException.conflict("INSUFFICIENT_STOCK", "Only " + qtyText(s.productId(), s.available()) + " free");
        db.sql("UPDATE retailer_inventory SET on_hand_qty = on_hand_qty - ?, version = version + 1 WHERE id = ?").params(r.qty(), s.id()).update();
        ledgerShop("WASTAGE", lockShopById(s.id()), r.qty(), Ref.NONE, r.reason(), userId);
    }

    // ------------------------------------------------------------------ expiry
    /** Marks batches past best-before as EXPIRED and blocks their unreserved stock (FR-033). Returns expired batch ids. */
    @Transactional
    public List<Long> expireDueBatches() {
        List<Long> ids = db.sql("SELECT id FROM egg_batches WHERE status IN ('ACTIVE','BLOCKED') AND best_before_date <= CURDATE() ORDER BY id FOR UPDATE")
                .query(Long.class).list();
        for (long id : ids) {
            db.sql("UPDATE egg_batches SET status = 'EXPIRED' WHERE id = ?").param(id).update();
            FarmRow f = lockFarm(id);
            int fq = f.onHandQty() - f.blockedQty();
            if (fq > 0) {
                db.sql("UPDATE farm_inventory SET blocked_qty = on_hand_qty, version = version + 1 WHERE id = ?").param(f.id()).update();
                ledgerFarm("EXPIRY", lockFarm(id), fq, Ref.NONE, "Best-before reached", null);
            }
            List<ShopRow> shops = db.sql("""
                    SELECT id, retailer_id, batch_id, product_id, best_before_date, on_hand_qty, reserved_qty, blocked_qty
                    FROM retailer_inventory WHERE batch_id = ? ORDER BY id FOR UPDATE""").param(id).query(ShopRow.class).list();
            for (ShopRow s : shops) {
                int q = s.available();
                if (q > 0) {
                    db.sql("UPDATE retailer_inventory SET blocked_qty = blocked_qty + ?, version = version + 1 WHERE id = ?").params(q, s.id()).update();
                    ledgerShop("EXPIRY", lockShopById(s.id()), q, Ref.NONE, "Best-before reached", null);
                }
            }
        }
        return ids;
    }

    // ------------------------------------------------------------------ ledger
    private void ledgerFarm(String type, FarmRow f, int qty, Ref ref, String reason, Long userId) {
        db.sql("""
                INSERT INTO stock_transactions (txn_type, location_type, retailer_id, batch_id, product_id, qty,
                    on_hand_after, reserved_after, blocked_after, ref_type, ref_id, reason, created_by)
                VALUES (?, 'FARM', NULL, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?)""")
                .params(type, f.batchId(), f.productId(), qty, f.onHandQty(), f.blockedQty(), ref.type(), ref.id(), reason, userId)
                .update();
    }

    private void ledgerShop(String type, ShopRow s, int qty, Ref ref, String reason, Long userId) {
        db.sql("""
                INSERT INTO stock_transactions (txn_type, location_type, retailer_id, batch_id, product_id, qty,
                    on_hand_after, reserved_after, blocked_after, ref_type, ref_id, reason, created_by)
                VALUES (?, 'RETAILER', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""")
                .params(type, s.retailerId(), s.batchId(), s.productId(), qty, s.onHandQty(), s.reservedQty(), s.blockedQty(),
                        ref.type(), ref.id(), reason, userId)
                .update();
    }

    private static List<Allocation> sorted(List<Allocation> a) {
        return a.stream().sorted(java.util.Comparator.comparingLong(Allocation::retailerInventoryId)).toList();
    }

    private static long requireRetailer(StockChangeReq r) {
        if (r.retailerId() == null) throw ApiException.badRequest("retailerId is required for RETAILER location");
        return r.retailerId();
    }

    private static long requireRetailer(AdjustReq r) {
        if (r.retailerId() == null) throw ApiException.badRequest("retailerId is required for RETAILER location");
        return r.retailerId();
    }

    public ApiException insufficient(String where, long productId, int requested, int available) {
        return new ApiException(org.springframework.http.HttpStatus.CONFLICT, "INSUFFICIENT_STOCK",
                "Only " + qtyText(productId, available) + " available at " + where,
                List.of(Map.of("productId", productId, "requested", requested, "available", available)));
    }
}
