package com.edids.order;

import com.edids.common.Geo;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.Comparator;
import java.util.List;

/** Finds retailers eligible to serve a location, nearest first (BR-20, FR-041). */
@Service
public class AssignmentService {
    private final JdbcClient db;
    private final ZoneId zone;

    public AssignmentService(JdbcClient db, @org.springframework.beans.factory.annotation.Value("${edids.business-zone:Asia/Kolkata}") String zone) {
        this.db = db;
        this.zone = ZoneId.of(zone);
    }

    public record Candidate(long id, String shopName, String contactMobile, BigDecimal latitude, BigDecimal longitude,
                            BigDecimal serviceRadiusKm, LocalTime openingTime, LocalTime closingTime, boolean autoAccept,
                            double distanceKm) {}

    record Row(long id, String shopName, String contactMobile, BigDecimal latitude, BigDecimal longitude,
               BigDecimal serviceRadiusKm, LocalTime openingTime, LocalTime closingTime, boolean autoAccept) {}

    /** Active retailers serving the pincode, inside their radius; open ones only when {@code openOnly}. */
    public List<Candidate> eligible(String pincode, double lat, double lng, boolean openOnly) {
        LocalTime now = LocalTime.now(zone);
        return db.sql("""
                SELECT DISTINCT r.id, r.shop_name, r.contact_mobile, r.latitude, r.longitude, r.service_radius_km,
                       r.opening_time, r.closing_time, r.auto_accept
                FROM retailers r JOIN retailer_service_areas a ON a.retailer_id = r.id AND a.is_active = TRUE
                WHERE r.status = 'ACTIVE' AND a.pincode = ?""").param(pincode).query(Row.class).list().stream()
                .map(r -> new Candidate(r.id(), r.shopName(), r.contactMobile(), r.latitude(), r.longitude(), r.serviceRadiusKm(),
                        r.openingTime(), r.closingTime(), r.autoAccept(),
                        Geo.km(lat, lng, r.latitude().doubleValue(), r.longitude().doubleValue())))
                .filter(c -> c.distanceKm() <= c.serviceRadiusKm().doubleValue())
                .filter(c -> !openOnly || isOpen(c.openingTime(), c.closingTime(), now))
                .sorted(Comparator.comparingDouble(Candidate::distanceKm).thenComparingLong(Candidate::id))
                .toList();
    }

    static boolean isOpen(LocalTime open, LocalTime close, LocalTime now) {
        return open.isBefore(close) ? !now.isBefore(open) && now.isBefore(close) : !now.isBefore(open) || now.isBefore(close);
    }
}
