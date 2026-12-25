package com.edids.feedback;

import com.edids.common.ApiException;
import com.edids.common.BusinessDays;
import com.edids.notification.NotificationService;
import com.edids.order.OrderStatus;
import jakarta.validation.constraints.*;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

/** Customers rate a delivered order once. The owner is told about each rating. */
@Service
public class FeedbackService {
    private static final int LOW = 2;
    private static final String TIME = " AND (:f IS NULL OR f.created_at >= :f) AND (:t IS NULL OR f.created_at < :t)";
    private final JdbcClient db;
    private final NotificationService notify;
    private final BusinessDays days;

    public FeedbackService(JdbcClient db, NotificationService notify, BusinessDays days) { this.db = db; this.notify = notify; this.days = days; }

    public record RatingReq(@NotNull @Min(1) @Max(5) Integer rating, @Size(max = 300) String remarks) {}

    public record Item(long orderId, String orderNo, String customerName, String shopName, int rating, String remarks, LocalDateTime createdAt) {}

    /** {@code average} is null when nobody has rated yet. */
    public record Summary(Double average, int count, int lowCount, List<Item> items, List<Stars> stars) {}

    /** How many customers gave this number of stars. */
    public record Stars(int rating, int count) {}

    /** {@code average} is null for a shop without ratings in this time. */
    public record ShopRating(long retailerId, String shopName, Double average, int count, int lowCount) {}

    @Transactional
    public void rate(long orderId, long customerId, RatingReq r) {
        record O(String orderNo, long customerId, long retailerId, String status) {}
        O o = db.sql("SELECT order_no, customer_id, retailer_id, status FROM orders WHERE id = ?").param(orderId).query(O.class)
                .optional().filter(x -> x.customerId() == customerId).orElseThrow(() -> ApiException.notFound("Order"));
        if (!OrderStatus.DELIVERED.equals(o.status()))
            throw ApiException.conflict("NOT_DELIVERED", "You can rate the order after delivery");
        String remarks = r.remarks() == null || r.remarks().isBlank() ? null : r.remarks().trim();
        try {
            db.sql("INSERT INTO customer_feedback (order_id, customer_id, retailer_id, rating, remarks) VALUES (?,?,?,?,?)")
                    .params(orderId, customerId, o.retailerId(), r.rating(), remarks).update();
        } catch (DuplicateKeyException e) {
            throw ApiException.conflict("ALREADY_RATED", "You have already rated this order");
        }
        boolean low = r.rating() <= LOW;
        notify.toOwners(low ? "LOW_RATING" : "RATING", (low ? "Low rating: " : "Rating: ") + r.rating() + " of 5", o.orderNo() + (remarks == null ? "" : ": " + remarks), "ORDER", orderId);
    }

    /** All shops, the best average first; a shop without ratings comes last. */
    public List<ShopRating> byShop(LocalDate from, LocalDate to) {
        return db.sql("""
                SELECT r.id AS retailer_id, r.shop_name, ROUND(AVG(f.rating), 1) AS average, COUNT(f.order_id) AS count,
                       COALESCE(SUM(f.rating <= :low), 0) AS low_count
                FROM retailers r LEFT JOIN customer_feedback f ON f.retailer_id = r.id AND f.created_at >= :f AND f.created_at < :t
                WHERE r.status = 'ACTIVE' OR f.order_id IS NOT NULL
                GROUP BY r.id ORDER BY AVG(f.rating) DESC, count DESC, r.shop_name""")
                .param("low", LOW).param("f", days.start(from)).param("t", days.start(to.plusDays(1))).query(ShopRating.class).list();
    }

    /** Without dates all ratings are counted. */
    public Summary summary(Long retailerId, boolean lowOnly, LocalDate from, LocalDate to, int limit, int offset) {
        LocalDateTime f = from == null ? null : days.start(from), t0 = to == null ? null : days.start(to.plusDays(1));
        record Total(Double average, int count, int lowCount) {}
        Total t = db.sql("""
                SELECT ROUND(AVG(rating), 1) AS average, COUNT(*) AS count, COALESCE(SUM(rating <= :low), 0) AS low_count
                FROM customer_feedback f WHERE (:r IS NULL OR f.retailer_id = :r)""" + TIME)
                .param("low", LOW).param("r", retailerId).param("f", f).param("t", t0).query(Total.class).single();
        List<Item> items = db.sql("""
                SELECT f.order_id, o.order_no, u.full_name AS customer_name, r.shop_name, f.rating, f.remarks, f.created_at
                FROM customer_feedback f JOIN orders o ON o.id = f.order_id JOIN users u ON u.id = f.customer_id
                JOIN retailers r ON r.id = f.retailer_id
                WHERE (:r IS NULL OR f.retailer_id = :r) AND f.rating <= :max""" + TIME + """
                \sORDER BY f.created_at DESC, f.order_id DESC LIMIT :l OFFSET :o""")
                .param("r", retailerId).param("f", f).param("t", t0).param("max", lowOnly ? LOW : 5).param("l", limit).param("o", offset).query(Item.class).list();
        List<Stars> stars = db.sql("SELECT f.rating, COUNT(*) AS count FROM customer_feedback f WHERE (:r IS NULL OR f.retailer_id = :r)" + TIME + " GROUP BY f.rating")
                .param("r", retailerId).param("f", f).param("t", t0).query(Stars.class).list();
        return new Summary(t.average(), t.count(), t.lowCount(), items, stars);
    }
}
