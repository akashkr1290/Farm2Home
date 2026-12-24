package com.edids.validity;

import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;

public class ValidityControllers {

    /** For the owner and the shops: when the plan ends and whom to call. */
    @RestController
    @RequestMapping("/api/v1/me/app-status")
    public static class Mine {
        private final AppValidity validity;
        public Mine(AppValidity validity) { this.validity = validity; }

        @GetMapping
        @PreAuthorize("hasAnyRole('FARM_STAFF', 'RETAILER')")
        public AppValidity.Status status() { return validity.status(); }
    }

    @RestController
    @RequestMapping("/api/v1/admin/validity")
    @PreAuthorize("hasRole('ADMIN')")
    public static class Admin {
        public record SetReq(LocalDate validUntil) {}
        public record StopReq(@NotBlank String password) {}

        private final AppValidity validity;
        public Admin(AppValidity validity) { this.validity = validity; }

        @GetMapping
        public AppValidity.Status status() { return validity.status(); }

        @GetMapping("/history")
        public List<AppValidity.Change> history() { return validity.history(); }

        @PostMapping
        public AppValidity.Status set(@RequestBody SetReq r) { return validity.set(r.validUntil(), AuthUser.current().id()); }

        @PostMapping("/stop")
        public AppValidity.Status stop(@Valid @RequestBody StopReq r) { return validity.stop(r.password(), AuthUser.current().id()); }
    }
}
