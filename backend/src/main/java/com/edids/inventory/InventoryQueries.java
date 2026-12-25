package com.edids.inventory;

import com.edids.catalog.BaseUnit;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

/** Read-only inventory views for owner and retailer screens. */
@Service
public class InventoryQueries {
    private final JdbcClient db;

    public InventoryQueries(JdbcClient db) { this.db = db; }

    public List<Map<String, Object>> farmSummary() {
        return db.sql("""
                SELECT p.id AS productId, p.name AS productName, p.base_unit AS baseUnit,
                       COALESCE(SUM(f.on_hand_qty),0) AS onHand, COALESCE(SUM(f.blocked_qty),0) AS blocked,
                       COALESCE(SUM(CASE WHEN b.status='ACTIVE' AND b.best_before_date > CURDATE() THEN f.on_hand_qty - f.blocked_qty ELSE 0 END),0) AS available,
                       COALESCE(SUM(f.in_transit_qty),0) AS inTransit
                FROM products p LEFT JOIN farm_inventory f ON f.product_id = p.id LEFT JOIN egg_batches b ON b.id = f.batch_id
                GROUP BY p.id ORDER BY p.name""").query().listOfRows();
    }

    public record ShopBatch(long batchId, String batchCode, long productId, String productName, LocalDate collectionDate,
                            LocalDate bestBeforeDate, String batchStatus, int onHand, int reserved, int blocked, int available, BaseUnit baseUnit) {}

    public List<ShopBatch> shopBatches(long retailerId) {
        return db.sql("""
                SELECT b.id AS batch_id, b.batch_code, p.id AS product_id, p.name AS product_name, b.collection_date, b.best_before_date,
                       b.status AS batch_status, ri.on_hand_qty AS on_hand, ri.reserved_qty AS reserved, ri.blocked_qty AS blocked,
                       IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty, 0) AS available, p.base_unit
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id JOIN products p ON p.id = ri.product_id
                WHERE ri.retailer_id = ? AND ri.on_hand_qty > 0
                ORDER BY p.name, b.best_before_date""").param(retailerId).query(ShopBatch.class).list();
    }

    /** {@code low}: an active shop has less of this item than its warning level. {@code bestBefore} is of the batch sold first. */
    public record StockRow(long retailerId, String code, String shopName, long productId, String productName, String nameHi, String imageUrl,
                           BaseUnit baseUnit, int onHand, int reserved, int blocked, int available, LocalDate bestBefore, boolean low) {}

    /** Retailers x products matrix of available stock (owner screen A6). Other items count as low only in shops that have had them. */
    public List<StockRow> retailerMatrix() {
        return db.sql("""
                SELECT x.*, x.active AND x.available < x.threshold AND (x.base_unit = 'EGG' OR x.batches > 0) AS low FROM (
                    SELECT r.id AS retailer_id, r.code, r.shop_name, r.status = 'ACTIVE' AS active, p.id AS product_id, p.name AS product_name, p.name_hi,
                           p.image_url, p.base_unit, p.low_stock_threshold AS threshold, COUNT(ri.id) AS batches,
                           COALESCE(SUM(ri.on_hand_qty),0) AS on_hand, COALESCE(SUM(ri.reserved_qty),0) AS reserved,
                           COALESCE(SUM(ri.blocked_qty),0) AS blocked,
                           COALESCE(SUM(IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty, 0)),0) AS available,
                           MIN(IF(b.status='ACTIVE' AND b.best_before_date > CURDATE() AND ri.on_hand_qty > ri.reserved_qty + ri.blocked_qty, b.best_before_date, NULL)) AS best_before
                    FROM retailers r CROSS JOIN products p
                    LEFT JOIN retailer_inventory ri ON ri.retailer_id = r.id AND ri.product_id = p.id
                    LEFT JOIN egg_batches b ON b.id = ri.batch_id
                    WHERE p.status = 'ACTIVE' GROUP BY r.id, p.id) x
                ORDER BY x.code, x.product_name""").query(StockRow.class).list();
    }

    public record ShopBatchRow(long retailerId, String shopName, String batchCode, String productName, String nameHi, BaseUnit baseUnit,
                               LocalDate bestBefore, int available) {}

    /** Sellable stock of all shops by batch, oldest date first. */
    public List<ShopBatchRow> shopBatchesByDate() {
        return db.sql("""
                SELECT r.id AS retailer_id, r.shop_name, b.batch_code, p.name AS product_name, p.name_hi, p.base_unit, b.best_before_date AS best_before,
                       ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty AS available
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id JOIN products p ON p.id = ri.product_id
                JOIN retailers r ON r.id = ri.retailer_id
                WHERE b.status = 'ACTIVE' AND b.best_before_date > CURDATE() AND ri.on_hand_qty > ri.reserved_qty + ri.blocked_qty
                ORDER BY b.best_before_date, p.name, r.shop_name""").query(ShopBatchRow.class).list();
    }

    /** One item of a collection day: how much came in, was sent to shops and is still at the farm. */
    public record DayRow(LocalDate day, long productId, String productName, String nameHi, BaseUnit baseUnit, int collected, int sent, int atFarm) {}

    /** What one shop got of one item of a day. */
    public record DayShopRow(long retailerId, String shopName, String productName, String nameHi, BaseUnit baseUnit, int sent) {}

    /** One item of a delivery to a shop, only from the batches of the day. The received numbers are null until the shop counts. */
    public record DayDelivery(long dispatchId, String dispatchNo, String status, LocalDateTime dispatchedAt, LocalDateTime receivedAt, String productName,
                              String nameHi, BaseUnit baseUnit, int sent, Integer received, Integer damaged, Integer missing) {}

    private static final String SENT = "d.status NOT IN ('DRAFT', 'CANCELLED')";

    /** Newest day first; up to 120 days. With a status only batches in that status are counted. */
    public List<DayRow> batchDays(LocalDate from, String status) {
        return db.sql("""
                SELECT b.collection_date AS day, p.id AS product_id, p.name AS product_name, p.name_hi, p.base_unit, SUM(b.initial_qty) AS collected,
                       SUM((SELECT COALESCE(SUM(i.dispatched_qty), 0) FROM stock_dispatch_items i JOIN stock_dispatches d ON d.id = i.dispatch_id
                            WHERE i.batch_id = b.id AND %s)) AS sent,
                       SUM(f.on_hand_qty) AS at_farm
                FROM egg_batches b JOIN products p ON p.id = b.product_id JOIN farm_inventory f ON f.batch_id = b.id
                JOIN (SELECT DISTINCT collection_date FROM egg_batches WHERE (:f IS NULL OR collection_date >= :f) AND (:s IS NULL OR status = :s)
                      ORDER BY collection_date DESC LIMIT 120) x ON x.collection_date = b.collection_date
                WHERE (:s IS NULL OR b.status = :s)
                GROUP BY b.collection_date, p.id ORDER BY b.collection_date DESC, p.name""".formatted(SENT))
                .param("f", from).param("s", status).query(DayRow.class).list();
    }

    public List<DayShopRow> batchDayShops(LocalDate day) {
        return db.sql("""
                SELECT r.id AS retailer_id, r.shop_name, p.name AS product_name, p.name_hi, p.base_unit, SUM(i.dispatched_qty) AS sent
                FROM stock_dispatch_items i JOIN stock_dispatches d ON d.id = i.dispatch_id JOIN egg_batches b ON b.id = i.batch_id
                JOIN products p ON p.id = i.product_id JOIN retailers r ON r.id = d.retailer_id
                WHERE b.collection_date = ? AND %s GROUP BY r.id, p.id ORDER BY r.shop_name, r.id, p.name""".formatted(SENT))
                .param(day).query(DayShopRow.class).list();
    }

    public List<DayDelivery> batchDayDeliveries(LocalDate day, long retailerId) {
        return db.sql("""
                SELECT d.id AS dispatch_id, d.dispatch_no, d.status, d.dispatched_at, d.received_at, p.name AS product_name, p.name_hi, p.base_unit,
                       SUM(i.dispatched_qty) AS sent, SUM(i.received_qty) AS received, SUM(i.damaged_qty) AS damaged, SUM(i.short_qty) AS missing
                FROM stock_dispatch_items i JOIN stock_dispatches d ON d.id = i.dispatch_id JOIN egg_batches b ON b.id = i.batch_id
                JOIN products p ON p.id = i.product_id
                WHERE b.collection_date = ? AND d.retailer_id = ? AND %s GROUP BY d.id, p.id ORDER BY d.id DESC, p.name""".formatted(SENT))
                .params(day, retailerId).query(DayDelivery.class).list();
    }

    public List<Map<String, Object>> ledger(String type, Long retailerId, Long batchId, int limit, int offset) {
        return db.sql("""
                SELECT st.id, st.txn_type AS type, st.location_type AS location, st.retailer_id AS retailerId, st.batch_id AS batchId,
                       st.product_id AS productId, p.name AS productName, p.base_unit AS baseUnit, st.qty, st.on_hand_after AS onHandAfter, st.reserved_after AS reservedAfter,
                       st.blocked_after AS blockedAfter, st.ref_type AS refType, st.ref_id AS refId, st.reason,
                       st.created_by AS createdBy, st.created_at AS createdAt
                FROM stock_transactions st JOIN products p ON p.id = st.product_id
                WHERE (:t IS NULL OR st.txn_type = :t) AND (:r IS NULL OR st.retailer_id = :r) AND (:b IS NULL OR st.batch_id = :b)
                ORDER BY st.id DESC LIMIT :l OFFSET :o""")
                .param("t", type).param("r", retailerId).param("b", batchId).param("l", limit).param("o", offset)
                .query().listOfRows();
    }
}
