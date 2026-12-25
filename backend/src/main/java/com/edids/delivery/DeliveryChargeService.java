package com.edids.delivery;

import com.edids.common.ApiException;
import com.edids.common.Audit;
import com.edids.common.SettingsService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.Comparator;
import java.util.List;
import java.util.Map;

/**
 * Delivery charge by time of day and distance: a normal charge or that of a time slot for the first km, an amount for every
 * further km, and free delivery above an amount.
 */
@Service
public class DeliveryChargeService {
    private static final int DAY = 24 * 60;
    private static final String CHARGE = "delivery_charge", PER_KM = "delivery_charge_per_km", FREE_ABOVE = "free_delivery_above";
    private final JdbcClient db;
    private final SettingsService settings;
    private final Audit audit;
    private final ZoneId zone;

    public DeliveryChargeService(JdbcClient db, SettingsService settings, Audit audit, @Value("${edids.business-zone:Asia/Kolkata}") ZoneId zone) {
        this.db = db; this.settings = settings; this.audit = audit; this.zone = zone;
    }

    /** From {@code startTime} until just before {@code endTime}; may run past midnight. */
    public record Slot(@NotNull LocalTime startTime, @NotNull LocalTime endTime,
                       @NotNull @DecimalMin("0") @DecimalMax("9999") BigDecimal charge) {
        boolean contains(LocalTime t) { return minutes(startTime, t) < minutes(startTime, endTime); }

        private static int minutes(LocalTime from, LocalTime to) {
            return Math.floorMod((int) ChronoUnit.MINUTES.between(from, to), DAY);
        }
    }

    /** {@code freeAbove} 0 means that delivery is never free. Older apps send no {@code perKm}; it then stays as it is. */
    public record Charges(@NotNull @DecimalMin("0") @DecimalMax("9999") BigDecimal normalCharge,
                          @DecimalMin("0") @DecimalMax("999") BigDecimal perKm,
                          @NotNull @DecimalMin("0") @DecimalMax("999999") BigDecimal freeAbove,
                          @NotNull @Size(max = 12) List<@Valid Slot> slots) {}

    /** What a delivery costs right now. The times are null when the normal charge applies. */
    public record Now(BigDecimal firstKm, BigDecimal perKm, BigDecimal freeAbove, LocalTime from, LocalTime until) {
        /** Every started km after the first one costs extra; the distance counts as the customer sees it, with one decimal. */
        public BigDecimal forDistance(double km) {
            BigDecimal more = BigDecimal.valueOf(km).setScale(1, RoundingMode.HALF_UP).subtract(BigDecimal.ONE).setScale(0, RoundingMode.CEILING);
            return firstKm.add(perKm.multiply(more.max(BigDecimal.ZERO)));
        }

        public BigDecimal forOrder(BigDecimal itemsTotal, double km) {
            return freeAbove.signum() > 0 && itemsTotal.compareTo(freeAbove) >= 0 ? BigDecimal.ZERO : forDistance(km);
        }
    }

    public Charges charges() {
        return new Charges(settings.money(CHARGE, "20"), settings.money(PER_KM, "0"), settings.money(FREE_ABOVE, "200"),
                db.sql("SELECT start_time, end_time, charge FROM delivery_charge_slots ORDER BY start_time").query(Slot.class).list());
    }

    public Now now() { return at(LocalTime.now(zone).truncatedTo(ChronoUnit.MINUTES)); }

    Now at(LocalTime t) {
        Charges c = charges();
        return c.slots().stream().filter(s -> s.contains(t)).findFirst()
                .map(s -> new Now(s.charge(), c.perKm(), c.freeAbove(), s.startTime(), s.endTime()))
                .orElseGet(() -> new Now(c.normalCharge(), c.perKm(), c.freeAbove(), null, null));
    }

    @Transactional
    public Charges update(Charges c, long userId) {
        List<Slot> slots = c.slots().stream()
                .map(s -> new Slot(s.startTime().truncatedTo(ChronoUnit.MINUTES), s.endTime().truncatedTo(ChronoUnit.MINUTES), s.charge()))
                .sorted(Comparator.comparing(Slot::startTime)).toList();
        for (Slot a : slots) {
            if (a.startTime().equals(a.endTime())) throw ApiException.badRequest("Start and end time cannot be the same");
            for (Slot b : slots) {
                if (a != b && a.contains(b.startTime()))
                    throw ApiException.badRequest("Two times overlap: " + a.startTime() + "-" + a.endTime() + " and " + b.startTime() + "-" + b.endTime());
            }
        }
        Charges old = charges();
        db.sql("UPDATE settings SET value = ?, updated_by = ? WHERE setting_key = ?").params(c.normalCharge().toPlainString(), userId, CHARGE).update();
        if (c.perKm() != null)
            db.sql("UPDATE settings SET value = ?, updated_by = ? WHERE setting_key = ?").params(c.perKm().toPlainString(), userId, PER_KM).update();
        db.sql("UPDATE settings SET value = ?, updated_by = ? WHERE setting_key = ?").params(c.freeAbove().toPlainString(), userId, FREE_ABOVE).update();
        db.sql("DELETE FROM delivery_charge_slots").update();
        for (Slot s : slots)
            db.sql("INSERT INTO delivery_charge_slots (start_time, end_time, charge) VALUES (?,?,?)").params(s.startTime(), s.endTime(), s.charge()).update();
        Charges saved = charges();
        audit.log(userId, "SETTING_UPDATE", CHARGE, null, Map.of("value", old), Map.of("value", saved));
        return saved;
    }
}
