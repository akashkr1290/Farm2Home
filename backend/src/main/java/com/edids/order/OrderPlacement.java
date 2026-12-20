package com.edids.order;

import com.edids.common.ApiException;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.dao.PessimisticLockingFailureException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import java.util.Map;

/** Retries placement on lock timeouts/deadlocks (SRS 10.4) and records rejected demand for reports (FR-057). */
@Component
public class OrderPlacement {
    private final OrderService orders;
    private final JdbcClient db;
    private final MeterRegistry metrics;

    public OrderPlacement(OrderService orders, JdbcClient db, MeterRegistry metrics) {
        this.orders = orders; this.db = db; this.metrics = metrics;
    }

    public OrderDtos.Order place(long customerId, String idemKey, OrderDtos.PlaceReq req) {
        for (int attempt = 1; ; attempt++) {
            try {
                OrderDtos.Order o = orders.place(customerId, idemKey, req);
                metrics.counter("edids.orders.placed", "payment", req.paymentMethod()).increment();
                return o;
            } catch (PessimisticLockingFailureException e) {
                if (attempt >= 3) throw new ApiException(HttpStatus.SERVICE_UNAVAILABLE, "SERVICE_UNAVAILABLE", "Please try again");
            } catch (ApiException e) {
                if (Map.of("INSUFFICIENT_STOCK", 1, "NOT_SERVICEABLE", 1, "SHOP_CLOSED", 1).containsKey(e.code())) {
                    recordRejection(customerId, req, e.code());
                    metrics.counter("edids.orders.rejected", "reason", e.code()).increment();
                }
                throw e;
            }
        }
    }

    private void recordRejection(long customerId, OrderDtos.PlaceReq req, String reason) {
        String pin = db.sql("SELECT pincode FROM customer_addresses WHERE id = ?").param(req.addressId()).query(String.class).optional().orElse(null);
        for (var i : req.items()) {
            db.sql("INSERT INTO order_rejections (customer_id, pincode, product_id, requested_qty, reason) VALUES (?,?,?,?,?)")
                    .params(customerId, pin, i.productId(), i.unitCount(), reason).update();
        }
    }
}
