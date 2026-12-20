package com.edids.order;

import java.util.Map;
import java.util.Set;

/** Order lifecycle (SRS 4.6). Payment status is tracked separately (BR-40). */
public final class OrderStatus {
    private OrderStatus() {}

    public static final String CONFIRMED = "CONFIRMED", ACCEPTED = "ACCEPTED_BY_RETAILER", PREPARING = "PREPARING",
            OUT = "OUT_FOR_DELIVERY", DELIVERED = "DELIVERED", FAILED = "DELIVERY_FAILED", CANCELLED = "CANCELLED";

    public static final Set<String> OPEN = Set.of(CONFIRMED, ACCEPTED, PREPARING, OUT, FAILED);
    public static final Set<String> REASSIGNABLE = Set.of(CONFIRMED, ACCEPTED, PREPARING);

    /** Retailer-driven transitions. */
    static final Map<String, Set<String>> RETAILER = Map.of(
            CONFIRMED, Set.of(ACCEPTED),
            ACCEPTED, Set.of(PREPARING),
            PREPARING, Set.of(OUT),
            OUT, Set.of(DELIVERED, FAILED),
            FAILED, Set.of(OUT));

    static final Map<String, String> TIMESTAMP = Map.of(
            ACCEPTED, "accepted_at", PREPARING, "preparing_at", OUT, "out_for_delivery_at",
            DELIVERED, "delivered_at", FAILED, "failed_at", CANCELLED, "cancelled_at");

    /** Statuses a customer may cancel from, given the owner setting "customer_cancel_until" (default PREPARING). */
    static Set<String> customerCancellable(String until) {
        return switch (until) {
            case "CONFIRMED" -> Set.of(CONFIRMED);
            case "ACCEPTED_BY_RETAILER" -> Set.of(CONFIRMED, ACCEPTED);
            default -> Set.of(CONFIRMED, ACCEPTED, PREPARING);
        };
    }
}
