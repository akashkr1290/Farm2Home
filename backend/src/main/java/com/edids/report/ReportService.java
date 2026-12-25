package com.edids.report;

import com.edids.catalog.BaseUnit;
import com.edids.catalog.CatalogService;
import com.edids.common.BusinessDays;
import com.edids.inventory.InventoryQueries;
import com.edids.inventory.InventoryQueries.StockRow;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Read-only reports (SRS 3.10). All take an inclusive date range on order confirmation date. */
@Service
public class ReportService {
    private final JdbcClient db;
    private final BusinessDays days;
    private final InventoryQueries stock;

    public ReportService(JdbcClient db, BusinessDays days, InventoryQueries stock) {
        this.db = db; this.days = days; this.stock = stock;
    }

    public Map<String, Object> dashboard() {
        Map<String, Object> m = new LinkedHashMap<>();
        LocalDateTime today = days.start(days.today());
        m.put("farm", db.sql("""
                SELECT COALESCE(SUM(IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), f.on_hand_qty - f.blocked_qty, 0)),0) AS available,
                       COALESCE(SUM(f.in_transit_qty),0) AS inTransit, COALESCE(SUM(f.blocked_qty),0) AS blocked
                FROM farm_inventory f JOIN egg_batches b ON b.id = f.batch_id JOIN products p ON p.id = f.product_id WHERE p.base_unit = 'EGG'""").query().singleRow());
        m.put("retailers", db.sql("""
                SELECT COALESCE(SUM(IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty, 0)),0) AS available,
                       COALESCE(SUM(ri.reserved_qty),0) AS reserved
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id JOIN products p ON p.id = ri.product_id WHERE p.base_unit = 'EGG'""").query().singleRow());
        m.put("today", db.sql("""
                SELECT COUNT(*) AS orders,
                       COALESCE(SUM(status = 'DELIVERED'),0) AS delivered,
                       COALESCE(SUM(status IN ('CONFIRMED','ACCEPTED_BY_RETAILER','PREPARING','OUT_FOR_DELIVERY','DELIVERY_FAILED')),0) AS pending,
                       COALESCE(SUM(status = 'CANCELLED'),0) AS cancelled,
                       COALESCE(SUM(IF(status = 'DELIVERED', grand_total, 0)),0) AS revenue
                FROM orders WHERE confirmed_at >= ?""").param(today).query().singleRow());
        m.put("codPendingAmount", db.sql("""
                SELECT COALESCE(SUM(o.grand_total),0) FROM orders o
                WHERE o.status = 'DELIVERED' AND o.payment_status <> 'PAID'""").query(java.math.BigDecimal.class).single());
        m.put("onlinePaidToday", db.sql("SELECT COALESCE(SUM(amount),0) FROM payments WHERE method='ONLINE' AND status='PAID' AND paid_at >= ?").param(today)
                .query(java.math.BigDecimal.class).single());
        m.put("nearExpiryBatches", db.sql("""
                SELECT b.id, b.batch_code AS batchCode, p.name AS productName, b.best_before_date AS bestBefore
                FROM egg_batches b JOIN products p ON p.id = b.product_id
                WHERE b.status = 'ACTIVE' AND b.best_before_date <= CURDATE() + INTERVAL p.near_expiry_days DAY ORDER BY b.best_before_date LIMIT 20""")
                .query().listOfRows());
        m.put("salesToday", db.sql("""
                SELECT (SELECT COALESCE(SUM(grand_total),0) FROM orders WHERE status = 'DELIVERED' AND delivered_at >= :d) AS delivery,
                       (SELECT COALESCE(SUM(grand_total),0) FROM counter_sales WHERE status = 'DONE' AND created_at >= :d) AS counter""")
                .param("d", today).query().singleRow());
        m.put("salesLast7Days", db.sql("""
                SELECT DATE(at + INTERVAL :z MINUTE) AS day, SUM(amount) AS revenue FROM (
                    SELECT delivered_at AS at, grand_total AS amount FROM orders WHERE status = 'DELIVERED' AND delivered_at >= :f
                    UNION ALL SELECT created_at, grand_total FROM counter_sales WHERE status = 'DONE' AND created_at >= :f) x
                GROUP BY DATE(at + INTERVAL :z MINUTE) ORDER BY day""")
                .param("z", days.offsetMinutes()).param("f", days.start(days.today().minusDays(6))).query().listOfRows());
        m.put("attention", db.sql("""
                SELECT (SELECT COUNT(*) FROM complaints WHERE status = 'OPEN') AS problems,
                       (SELECT COUNT(*) FROM batch_requests WHERE status = 'PENDING') AS requests""").query().singleRow());
        m.put("shopCash", db.sql("""
                SELECT (SELECT COALESCE(SUM(amount), 0) FROM shop_ledger WHERE account = 'CASH') AS total,
                       (SELECT COUNT(*) FROM cash_handovers WHERE status = 'SENT') AS waiting""").query().singleRow());
        m.put("lowStockShops", stock.retailerMatrix().stream().filter(StockRow::low).map(StockRow::retailerId).distinct().count());
        return m;
    }

    public List<Map<String, Object>> report(String type, LocalDate from, LocalDate to, Long retailerId) {
        String sql = switch (type) {
            case "sales" -> """
                    SELECT DATE(o.delivered_at + INTERVAL :z MINUTE) AS day, r.shop_name AS shop, oi.product_name_snapshot AS product, oi.sale_unit AS size,
                           SUM(oi.unit_count) AS units, SUM(oi.egg_qty) AS eggs, p.base_unit AS base, SUM(oi.line_total) AS revenue
                    FROM orders o JOIN order_items oi ON oi.order_id = o.id JOIN retailers r ON r.id = o.retailer_id
                    JOIN products p ON p.id = oi.product_id
                    WHERE o.status = 'DELIVERED' AND o.delivered_at >= :f AND o.delivered_at < :t AND (:r IS NULL OR o.retailer_id = :r)
                    GROUP BY DATE(o.delivered_at + INTERVAL :z MINUTE), r.shop_name, oi.product_name_snapshot, oi.sale_unit, p.base_unit ORDER BY day, shop, product, MIN(oi.egg_qty DIV oi.unit_count)""";
            case "cod" -> """
                    SELECT r.shop_name AS shop, COUNT(*) AS deliveredCodOrders,
                           SUM(IF(o.payment_status = 'PAID', o.grand_total, 0)) AS collected,
                           SUM(IF(o.payment_status <> 'PAID', o.grand_total, 0)) AS pending
                    FROM orders o JOIN retailers r ON r.id = o.retailer_id
                    WHERE o.status = 'DELIVERED' AND o.payment_method = 'COD' AND o.delivered_at >= :f AND o.delivered_at < :t
                      AND (:r IS NULL OR o.retailer_id = :r)
                    GROUP BY r.shop_name ORDER BY r.shop_name""";
            case "dispatch" -> """
                    SELECT d.dispatch_no AS dispatchNo, r.shop_name AS shop, d.status, d.dispatched_at AS dispatchedAt, d.received_at AS receivedAt,
                           SUM(i.dispatched_qty) AS dispatched, SUM(COALESCE(i.received_qty,0)) AS received,
                           SUM(COALESCE(i.damaged_qty,0)) AS damaged, SUM(COALESCE(i.short_qty,0)) AS short
                    FROM stock_dispatches d JOIN retailers r ON r.id = d.retailer_id JOIN stock_dispatch_items i ON i.dispatch_id = d.id
                    WHERE d.created_at >= :f AND d.created_at < :t AND (:r IS NULL OR d.retailer_id = :r)
                    GROUP BY d.id, d.dispatch_no, r.shop_name, d.status, d.dispatched_at, d.received_at ORDER BY d.id""";
            case "wastage" -> """
                    SELECT st.txn_type AS type, st.location_type AS location, COALESCE(r.shop_name, 'Farm') AS shop, p.name AS product,
                           SUM(st.qty) AS eggs, p.base_unit AS base
                    FROM stock_transactions st JOIN products p ON p.id = st.product_id LEFT JOIN retailers r ON r.id = st.retailer_id
                    WHERE st.txn_type IN ('WASTAGE','EXPIRY','TRANSIT_LOSS','WRITE_OFF','BLOCK')
                      AND st.created_at >= :f AND st.created_at < :t AND (:r IS NULL OR st.retailer_id = :r)
                    GROUP BY st.txn_type, st.location_type, shop, p.name, p.base_unit ORDER BY shop, type""";
            case "demand" -> """
                    SELECT x.pincode, SUM(x.orders) AS orders, SUM(x.rejected) AS rejectedRequests FROM (
                        SELECT JSON_UNQUOTE(JSON_EXTRACT(o.delivery_address_snapshot, '$.pincode')) AS pincode, COUNT(*) AS orders, 0 AS rejected
                        FROM orders o WHERE o.confirmed_at >= :f AND o.confirmed_at < :t AND (:r IS NULL OR o.retailer_id = :r)
                        GROUP BY pincode
                        UNION ALL
                        SELECT pincode, 0, COUNT(*) FROM order_rejections WHERE created_at >= :f AND created_at < :t GROUP BY pincode
                    ) x GROUP BY x.pincode ORDER BY orders DESC""";
            case "delivery-performance" -> """
                    SELECT r.shop_name AS shop, COUNT(*) AS orders, SUM(o.status = 'DELIVERED') AS delivered,
                           SUM(o.status = 'CANCELLED') AS cancelled,
                           (SELECT COUNT(*) FROM deliveries d WHERE d.retailer_id = r.id AND d.failed_at >= :f AND d.failed_at < :t) AS failedAttempts,
                           ROUND(AVG(IF(o.status = 'DELIVERED', TIMESTAMPDIFF(MINUTE, o.confirmed_at, o.delivered_at), NULL)),1) AS avgMinutesToDeliver
                    FROM orders o JOIN retailers r ON r.id = o.retailer_id
                    WHERE o.confirmed_at >= :f AND o.confirmed_at < :t AND (:r IS NULL OR o.retailer_id = :r)
                    GROUP BY r.id, r.shop_name ORDER BY r.shop_name""";
            case "batch-trace" -> """
                    SELECT b.batch_code AS batchCode, o.order_no AS orderNo, r.shop_name AS shop, oib.qty AS eggs, o.status, o.confirmed_at AS confirmedAt
                    FROM order_item_batches oib JOIN order_items oi ON oi.id = oib.order_item_id JOIN orders o ON o.id = oi.order_id
                    JOIN egg_batches b ON b.id = oib.batch_id JOIN retailers r ON r.id = o.retailer_id
                    WHERE o.confirmed_at >= :f AND o.confirmed_at < :t AND (:r IS NULL OR o.retailer_id = :r)
                    ORDER BY b.batch_code, o.id""";
            case "counter" -> """
                    SELECT s.created_at AS soldAt, s.sale_no AS saleNo, r.shop_name AS shop, s.buyer_name AS buyer,
                           (SELECT GROUP_CONCAT(i.unit_count, ' × ', i.product_name, """ + CatalogService.sizeSql("i.sale_unit") + """
                            ORDER BY i.id SEPARATOR ', ') FROM counter_sale_items i WHERE i.sale_id = s.id) AS items,
                           s.items_total AS billed, s.discount, s.grand_total AS revenue, s.pay_mode AS paidBy
                    FROM counter_sales s JOIN retailers r ON r.id = s.retailer_id
                    WHERE s.status = 'DONE' AND s.created_at >= :f AND s.created_at < :t AND (:r IS NULL OR s.retailer_id = :r) ORDER BY s.id""";
            case "ratings" -> """
                    SELECT f.created_at AS ratedAt, o.order_no AS orderNo, r.shop_name AS shop, f.rating, f.remarks
                    FROM customer_feedback f JOIN orders o ON o.id = f.order_id JOIN retailers r ON r.id = f.retailer_id
                    WHERE f.created_at >= :f AND f.created_at < :t AND (:r IS NULL OR f.retailer_id = :r) ORDER BY f.created_at""";
            case "problems" -> """
                    SELECT c.created_at AS reportedAt, CONCAT('C-', c.id) AS complaintNo, r.shop_name AS shop, p.name AS product, c.problem,
                           c.status, c.decision, IF(c.decision = 'MONEY_BACK', c.refund_amount, NULL) AS refund
                    FROM complaints c JOIN retailers r ON r.id = c.retailer_id JOIN products p ON p.id = c.product_id
                    WHERE c.created_at >= :f AND c.created_at < :t AND (:r IS NULL OR c.retailer_id = :r) ORDER BY c.id""";
            case "stock" -> """
                    SELECT r.shop_name AS shop, p.name AS product, p.base_unit AS base, SUM(IF(st.txn_type = 'RECEIPT_IN', st.qty, 0)) AS received,
                           SUM(CASE st.txn_type WHEN 'SALE' THEN CAST(st.qty AS SIGNED) WHEN 'SALE_RETURN' THEN -CAST(st.qty AS SIGNED) ELSE 0 END) AS sold
                    FROM stock_transactions st JOIN products p ON p.id = st.product_id JOIN retailers r ON r.id = st.retailer_id
                    WHERE st.txn_type IN ('RECEIPT_IN', 'SALE', 'SALE_RETURN') AND st.created_at >= :f AND st.created_at < :t
                      AND (:r IS NULL OR st.retailer_id = :r)
                    GROUP BY r.shop_name, p.name, p.base_unit ORDER BY r.shop_name, p.name""";
            default -> throw com.edids.common.ApiException.notFound("Report " + type);
        };
        List<Map<String, Object>> rows = db.sql(sql).param("f", days.start(from)).param("t", days.start(to.plusDays(1))).param("r", retailerId)
                .param("z", days.offsetMinutes()).query().listOfRows();
        for (var row : rows) { // stock of other items is in grams, millilitres or pieces
            Object base = row.remove("base");
            if (base == null || "EGG".equals(base)) continue;
            for (String c : List.of("eggs", "received", "sold"))
                if (row.get(c) instanceof Number n) row.put(c, BaseUnit.valueOf(base.toString()).text(n.intValue()));
        }
        return rows;
    }

    public static String toCsv(List<Map<String, Object>> rows) {
        if (rows.isEmpty()) return "";
        StringBuilder sb = new StringBuilder(String.join(",", rows.getFirst().keySet())).append('\n');
        for (var r : rows) {
            sb.append(String.join(",", r.values().stream().map(v -> {
                String s = v == null ? "" : v.toString();
                if (s.matches("^[=+\\-@].*")) s = "'" + s; // CSV injection guard
                return "\"" + s.replace("\"", "\"\"") + "\"";
            }).toList())).append('\n');
        }
        return sb.toString();
    }
}
