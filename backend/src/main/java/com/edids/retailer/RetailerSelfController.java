package com.edids.retailer;

import com.edids.security.AuthUser;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

@RestController
@RequestMapping("/api/v1/retailer")
public class RetailerSelfController {
    private final RetailerService svc;

    public RetailerSelfController(RetailerService svc) { this.svc = svc; }

    @GetMapping("/me")
    public Map<String, Object> me() {
        long rid = AuthUser.current().requireRetailer();
        return Map.of("shop", svc.get(rid), "serviceAreas", svc.areas(rid));
    }
}
