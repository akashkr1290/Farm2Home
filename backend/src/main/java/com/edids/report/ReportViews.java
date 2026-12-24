package com.edids.report;

import com.edids.common.ApiException;
import com.edids.common.BusinessDays;
import com.edids.common.SettingsService;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.*;

/** Reports as headline numbers, one bar per day and one row per shop. The tables with all details are in {@link ReportService}. */
@Service
public class ReportViews {
    public static final List<String> TOPICS = List.of("sales", "delivery", "ratings", "problems", "stock", "wastage", "payments", "areas");
    private final JdbcClient db;
    private final BusinessDays days;
    private final SettingsService settings;

    public ReportViews(JdbcClient db, BusinessDays days, SettingsService settings) { this.db = db; this.days = days; this.settings = settings; }

    /** {@code kind} says how the app writes the number: MONEY, COUNT, EGGS, MINUTES or STARS. No value means no data. */
    public record Tile(String key, BigDecimal value, String kind) {}

    public record Day(LocalDate day, BigDecimal value) {}

    /** Name of a shop or, for areas, a PIN code. The meaning of {@code second} is in {@link View#secondKey}. */
    public record Row(String name, BigDecimal value, BigDecimal second) {}

    public record View(String topic, List<Tile> tiles, String kind, List<Day> days, String secondKey, String secondKind, List<Row> rows) {}

    public record Headline(String topic, Tile tile) {}

    public List<Headline> overview(LocalDate from, LocalDate to, Long retailerId, Collection<String> topics) {
        return topics.stream().map(t -> new Headline(t, view(t, from, to, retailerId).tiles().getFirst())).toList();
    }

    /** {@code events} must give: at (UTC time), shop, a (value), b (second value). */
    private record Source(String events, String fold, String kind, String secondKey, String secondKind, boolean byArea) {}

    private static final String SALES = """
            SELECT o.delivered_at AS at, o.retailer_id AS rid, o.grand_total AS a, 0 AS b FROM orders o WHERE o.status = 'DELIVERED'
            UNION ALL SELECT s.created_at, s.retailer_id, s.grand_total, s.grand_total FROM counter_sales s WHERE s.status = 'DONE'""";
    /** a: minutes; b: 1 if it took longer than packing and travel should. */
    private static final String DELIVERY = """
            SELECT o.delivered_at AS at, o.retailer_id AS rid, TIMESTAMPDIFF(MINUTE, o.confirmed_at, o.delivered_at) AS a,
                   TIMESTAMPDIFF(MINUTE, o.confirmed_at, o.delivered_at) > %d + GREATEST(1, CEIL(COALESCE((SELECT x.distance_km FROM retailer_allocations x
                       WHERE x.order_id = o.id AND x.retailer_id = o.retailer_id ORDER BY x.id DESC LIMIT 1), 0) * %d)) AS b
            FROM orders o WHERE o.status = 'DELIVERED'""";
    private static final String RATINGS = "SELECT created_at AS at, retailer_id AS rid, rating AS a, rating <= 2 AS b FROM customer_feedback";
    private static final String PROBLEMS = "SELECT created_at AS at, retailer_id AS rid, 1 AS a, status = 'OPEN' AS b FROM complaints";
    private static final String SOLD = """
            SELECT st.created_at AS at, st.retailer_id AS rid,
                   CASE st.txn_type WHEN 'SALE' THEN CAST(st.qty AS SIGNED) WHEN 'SALE_RETURN' THEN -CAST(st.qty AS SIGNED) ELSE 0 END AS a,
                   IF(st.txn_type = 'RECEIPT_IN', st.qty, 0) AS b
            FROM stock_transactions st JOIN products p ON p.id = st.product_id
            WHERE p.base_unit = 'EGG' AND st.txn_type IN ('SALE', 'SALE_RETURN', 'RECEIPT_IN')""";
    /** Expired stock is counted when it is written off. b: lost at the shop. */
    private static final String WASTED = """
            SELECT st.created_at AS at, st.retailer_id AS rid, st.qty AS a, IF(st.retailer_id IS NULL, 0, st.qty) AS b
            FROM stock_transactions st JOIN products p ON p.id = st.product_id
            WHERE p.base_unit = 'EGG' AND st.txn_type IN ('WASTAGE', 'WRITE_OFF', 'TRANSIT_LOSS')""";
    /** a: received; b: delivered but not paid yet. */
    private static final String MONEY = """
            SELECT p.paid_at AS at, o.retailer_id AS rid, p.amount AS a, 0 AS b, IF(p.method = 'ONLINE', 'ONLINE', COALESCE(p.collected_mode, 'CASH')) AS mode
            FROM payments p JOIN orders o ON o.id = p.order_id WHERE p.status = 'PAID'
            UNION ALL SELECT s.created_at, s.retailer_id, s.grand_total, 0, s.pay_mode FROM counter_sales s WHERE s.status = 'DONE'
            UNION ALL SELECT o.delivered_at, o.retailer_id, 0, o.grand_total, 'PENDING' FROM orders o WHERE o.status = 'DELIVERED' AND o.payment_status <> 'PAID'""";
    private static final String AREAS = """
            SELECT o.confirmed_at AS at, o.retailer_id AS rid, 1 AS a, 0 AS b, JSON_UNQUOTE(JSON_EXTRACT(o.delivery_address_snapshot, '$.pincode')) AS area FROM orders o
            UNION ALL SELECT created_at, NULL, 0, 1, pincode FROM order_rejections""";

    private Source source(String topic) {
        return switch (topic) {
            case "sales" -> new Source(SALES, "SUM", "MONEY", "counter", "MONEY", false);
            case "delivery" -> new Source(DELIVERY.formatted(settings.integer("packing_minutes", 10), settings.integer("minutes_per_km", 4)),
                    "AVG", "MINUTES", "late", "COUNT", false);
            case "ratings" -> new Source(RATINGS, "AVG", "STARS", "low", "COUNT", false);
            case "problems" -> new Source(PROBLEMS, "SUM", "COUNT", "open", "COUNT", false);
            case "stock" -> new Source(SOLD, "SUM", "EGGS", "received", "EGGS", false);
            case "wastage" -> new Source(WASTED, "SUM", "EGGS", null, null, false);
            case "payments" -> new Source(MONEY, "SUM", "MONEY", "pending", "MONEY", false);
            case "areas" -> new Source(AREAS, "SUM", "COUNT", "rejected", "COUNT", true);
            default -> throw ApiException.notFound("Report " + topic);
        };
    }

    public View view(String topic, LocalDate from, LocalDate to, Long retailerId) {
        Source s = source(topic);
        List<Day> found = query(s, "SELECT DATE(e.at + INTERVAL :z MINUTE) AS day, " + s.fold() + "(e.a) AS value", "GROUP BY day ORDER BY day",
                from, to, retailerId, true).query(Day.class).list();
        List<Row> rows = query(s, (s.byArea() ? "SELECT COALESCE(e.area, '-')" : "SELECT COALESCE(r.shop_name, 'Farm')") + " AS name, " + s.fold()
                + "(e.a) AS value, SUM(e.b) AS second", "GROUP BY " + (s.byArea() ? "e.area" : "e.rid, r.shop_name") + " ORDER BY value DESC, name LIMIT 100",
                from, to, retailerId, false).query(Row.class).list();
        return new View(topic, tiles(topic, s, from, to, retailerId), s.kind(), everyDay(found, from, to), s.secondKey(), s.secondKind(), rows);
    }

    private JdbcClient.StatementSpec query(Source s, String select, String end, LocalDate from, LocalDate to, Long retailerId, boolean zone) {
        var q = db.sql(select + " FROM (" + s.events() + ") e LEFT JOIN retailers r ON r.id = e.rid"
                        + " WHERE e.at >= :f AND e.at < :t AND (:r IS NULL OR e.rid = :r) " + end)
                .param("f", days.start(from)).param("t", days.start(to.plusDays(1))).param("r", retailerId);
        return zone ? q.param("z", days.offsetMinutes()) : q;
    }

    private List<Tile> tiles(String topic, Source s, LocalDate from, LocalDate to, Long retailerId) {
        String extra = switch (topic) {
            case "payments" -> ", SUM(IF(e.mode = 'CASH', e.a, 0)) AS x, SUM(IF(e.mode = 'UPI', e.a, 0)) AS y, SUM(IF(e.mode = 'ONLINE', e.a, 0)) AS z";
            case "areas" -> ", COUNT(DISTINCT e.area) AS x, NULL AS y, NULL AS z";
            default -> ", COUNT(*) AS x, NULL AS y, NULL AS z";
        };
        record Sum(BigDecimal a, BigDecimal b, BigDecimal x, BigDecimal y, BigDecimal z) {}
        Sum n = query(s, "SELECT " + s.fold() + "(e.a) AS a, COALESCE(SUM(e.b), 0) AS b" + extra, "", from, to, retailerId, false).query(Sum.class).single();
        BigDecimal a = n.a() == null && "SUM".equals(s.fold()) ? BigDecimal.ZERO : n.a();
        return switch (topic) {
            case "sales" -> List.of(new Tile("total", a, "MONEY"), new Tile("delivery", a.subtract(n.b()), "MONEY"), new Tile("counter", n.b(), "MONEY"));
            case "delivery" -> List.of(new Tile("average", a, "MINUTES"), new Tile("late", n.b(), "COUNT"), new Tile("failed", failed(from, to, retailerId), "COUNT"));
            case "ratings" -> List.of(new Tile("average", a, "STARS"), new Tile("count", n.x(), "COUNT"), new Tile("low", n.b(), "COUNT"));
            case "problems" -> List.of(new Tile("total", a, "COUNT"), new Tile("open", n.b(), "COUNT"), new Tile("answered", a.subtract(n.b()), "COUNT"));
            case "stock" -> List.of(new Tile("sold", a, "EGGS"), new Tile("received", n.b(), "EGGS"), new Tile("left", left(retailerId), "EGGS"));
            case "wastage" -> List.of(new Tile("total", a, "EGGS"), new Tile("shops", n.b(), "EGGS"), new Tile("farm", a.subtract(n.b()), "EGGS"));
            case "payments" -> List.of(new Tile("total", a, "MONEY"), new Tile("cash", zero(n.x()), "MONEY"), new Tile("upi", zero(n.y()), "MONEY"),
                    new Tile("online", zero(n.z()), "MONEY"), new Tile("pending", n.b(), "MONEY"));
            default -> List.of(new Tile("total", a, "COUNT"), new Tile("areas", n.x(), "COUNT"), new Tile("rejected", n.b(), "COUNT"));
        };
    }

    private static BigDecimal zero(BigDecimal v) { return v == null ? BigDecimal.ZERO : v; }

    private BigDecimal failed(LocalDate from, LocalDate to, Long retailerId) {
        return db.sql("SELECT COUNT(*) FROM deliveries WHERE failed_at >= :f AND failed_at < :t AND (:r IS NULL OR retailer_id = :r)")
                .param("f", days.start(from)).param("t", days.start(to.plusDays(1))).param("r", retailerId).query(BigDecimal.class).single();
    }

    /** Eggs that can be sold in the shops now. */
    private BigDecimal left(Long retailerId) {
        return db.sql("""
                SELECT COALESCE(SUM(ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty), 0)
                FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id JOIN products p ON p.id = ri.product_id
                WHERE p.base_unit = 'EGG' AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE() AND (:r IS NULL OR ri.retailer_id = :r)""")
                .param("r", retailerId).query(BigDecimal.class).single();
    }

    /** Days without anything are shown as an empty place, up to three months. */
    private static List<Day> everyDay(List<Day> found, LocalDate from, LocalDate to) {
        if (from.plusDays(92).isBefore(to)) return found;
        Map<LocalDate, Day> m = new HashMap<>();
        found.forEach(d -> m.put(d.day(), d));
        return from.datesUntil(to.plusDays(1)).map(d -> m.getOrDefault(d, new Day(d, BigDecimal.ZERO))).toList();
    }
}
