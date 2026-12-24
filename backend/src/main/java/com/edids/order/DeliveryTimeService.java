package com.edids.order;

import com.edids.common.SettingsService;
import org.springframework.stereotype.Service;

import java.time.LocalDateTime;

/** Expected delivery time: a fixed time for packing, and a time that grows with the distance from the shop to the customer. */
@Service
public class DeliveryTimeService {
    private final SettingsService settings;

    public DeliveryTimeService(SettingsService settings) { this.settings = settings; }

    /** At least a minute, even next door. */
    int travelMinutes(double km) { return Math.max(1, (int) Math.ceil(km * settings.integer("minutes_per_km", 4))); }

    int totalMinutes(double km) { return settings.integer("packing_minutes", 10) + travelMinutes(km); }

    /** Null when the order is no longer coming. A shop that packs too long moves the time; leaving fixes it. */
    LocalDateTime expectedAt(String status, LocalDateTime confirmedAt, LocalDateTime outAt, double km) {
        return switch (status) {
            case OrderStatus.OUT -> outAt.plusMinutes(travelMinutes(km));
            case OrderStatus.CONFIRMED, OrderStatus.ACCEPTED, OrderStatus.PREPARING -> {
                LocalDateTime packed = confirmedAt.plusMinutes(settings.integer("packing_minutes", 10)), now = LocalDateTime.now();
                yield (packed.isAfter(now) ? packed : now).plusMinutes(travelMinutes(km));
            }
            default -> null;
        };
    }
}
