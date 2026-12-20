package com.edids.inventory;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

/** Read-only inventory views for owner and retailer screens. */
@Service
public class InventoryQueries {
    private final JdbcClient db;

    public InventoryQueries(JdbcClient db) { this.db = db; }

    public List<Map<String, Object>> farmSummary() {
        return db.sql("""
                SELECT p.id AS productId, p.name AS productName,
                       COALESCE(SUM(f.on_hand_qty),0) AS onHand, COALESCE(SUM(f.blocked_qty),0) AS blocked,
                       COALESCE(SUM(CASE WHEN b.status='ACTIVE' AND b.best_before_date > CURDATE() THEN f.on_hand_qty - f.blocked_qty ELSE 0 END),0) AS available,
                       COALESCE(SUM(f.in_transit_qty),0) AS inTransit
                FROM products p LEFT JOIN farm_inventory f ON f.product_id = p.id LEFT JOIN egg_batches b ON b.id = f.batch_id
                GROUP BY p.id, p.name ORDER BY p.name""").query().listOfRows();
    }

    public record ShopBatch(long batchId, String batchCode, long productId, String productName, LocalDate collectionDate,
                            LocalDate bestBeforeDate, String batchStatus, int onHand, int reserved, int blocked, int available) {}

    public List<ShopBatch> shopBatches(long retailerId) {
        return db.sql("""
                SELECT b.id AS batch_id, b.batch_code, p.id AS product_id, p.name AS product_name, b.collection_date, b.best_before_date,
                       b.status AS batch_status, ri.on_hand_qty AS on_hand, ri.reserved_qty AS reserved, ri.blocked_qty AS blocked,
                       IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty, 0) AS available
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id JOIN products p ON p.id = ri.product_id
                WHERE ri.retailer_id = ? AND ri.on_hand_qty > 0
                ORDER BY p.name, b.best_before_date""").param(retailerId).query(ShopBatch.class).list();
    }

    /** Retailers x products matrix of available eggs (owner screen A6). */
    public List<Map<String, Object>> retailerMatrix() {
        return db.sql("""
                SELECT r.id AS retailerId, r.code, r.shop_name AS shopName, p.id AS productId, p.name AS productName,
                       COALESCE(SUM(ri.on_hand_qty),0) AS onHand, COALESCE(SUM(ri.reserved_qty),0) AS reserved,
                       COALESCE(SUM(ri.blocked_qty),0) AS blocked,
                       COALESCE(SUM(IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty, 0)),0) AS available
                FROM retailers r CROSS JOIN products p
                LEFT JOIN retailer_inventory ri ON ri.retailer_id = r.id AND ri.product_id = p.id
                LEFT JOIN egg_batches b ON b.id = ri.batch_id
                WHERE p.status = 'ACTIVE'
                GROUP BY r.id, r.code, r.shop_name, p.id, p.name ORDER BY r.code, p.name""").query().listOfRows();
    }

    public List<Map<String, Object>> ledger(String type, Long retailerId, Long batchId, int limit, int offset) {
        return db.sql("""
                SELECT st.id, st.txn_type AS type, st.location_type AS location, st.retailer_id AS retailerId, st.batch_id AS batchId,
                       st.product_id AS productId, st.qty, st.on_hand_after AS onHandAfter, st.reserved_after AS reservedAfter,
                       st.blocked_after AS blockedAfter, st.ref_type AS refType, st.ref_id AS refId, st.reason,
                       st.created_by AS createdBy, st.created_at AS createdAt
                FROM stock_transactions st
                WHERE (:t IS NULL OR st.txn_type = :t) AND (:r IS NULL OR st.retailer_id = :r) AND (:b IS NULL OR st.batch_id = :b)
                ORDER BY st.id DESC LIMIT :l OFFSET :o""")
                .param("t", type).param("r", retailerId).param("b", batchId).param("l", limit).param("o", offset)
                .query().listOfRows();
    }
}
