package com.edids.delivery;

import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/admin/delivery-charges")
@PreAuthorize("hasRole('OWNER')")
public class DeliveryChargeController {
    private final DeliveryChargeService svc;
    public DeliveryChargeController(DeliveryChargeService svc) { this.svc = svc; }

    @GetMapping
    public DeliveryChargeService.Charges get() { return svc.charges(); }

    @PutMapping
    public DeliveryChargeService.Charges update(@Valid @RequestBody DeliveryChargeService.Charges c) { return svc.update(c, AuthUser.current().id()); }
}
