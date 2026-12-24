package com.edids.common;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.time.*;

/** Days of the business (India) as times of the database, which keeps UTC. */
@Component
public class BusinessDays {
    private final ZoneId zone;

    public BusinessDays(@Value("${edids.business-zone:Asia/Kolkata}") String zone) { this.zone = ZoneId.of(zone); }

    public LocalDate today() { return LocalDate.now(zone); }

    /** The moment the day begins, in UTC. */
    public LocalDateTime start(LocalDate day) { return day.atStartOfDay(zone).withZoneSameInstant(ZoneOffset.UTC).toLocalDateTime(); }

    /** Minutes to add to a database time for the day in the business zone. */
    public int offsetMinutes() { return zone.getRules().getOffset(Instant.now()).getTotalSeconds() / 60; }
}
