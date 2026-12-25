package com.edids.order;

import com.edids.common.Geo;
import com.edids.validity.AppValidity;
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
    private final AppValidity validity;
    private final ZoneId zone;

    public AssignmentService(JdbcClient db, AppValidity validity, @org.springframework.beans.factory.annotation.Value("${edids.business-zone:Asia/Kolkata}") String zone) {
        this.db = db; this.validity = validity;
        this.zone = ZoneId.of(zone);
    }

    public record Candidate(long id, String shopName, String contactMobile, String address, BigDecimal latitude, BigDecimal longitude,
                            BigDecimal serviceRadiusKm, LocalTime openingTime, LocalTime closingTime, boolean autoAccept,
                            double distanceKm) {}

    record Row(long id, String shopName, String contactMobile, String address, BigDecimal latitude, BigDecimal longitude,
               BigDecimal serviceRadiusKm, LocalTime openingTime, LocalTime closingTime, boolean autoAccept) {}

    /** Active retailers whose delivery circle covers the point; open ones only when {@code openOnly}. All are closed after the app plan ends. */
    public List<Candidate> eligible(double lat, double lng, boolean openOnly) {
        if (openOnly && validity.ended()) return List.of();
        LocalTime now = LocalTime.now(zone);
        return db.sql("""
                SELECT r.id, r.shop_name, r.contact_mobile, r.address, r.latitude, r.longitude, r.service_radius_km,
                       r.opening_time, r.closing_time, r.auto_accept
                FROM retailers r
                WHERE r.status = 'ACTIVE'""").query(Row.class).list().stream()
                .map(r -> new Candidate(r.id(), r.shopName(), r.contactMobile(), r.address(), r.latitude(), r.longitude(), r.serviceRadiusKm(),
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
