package com.edids.retailer;

import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/admin/retailers")
@PreAuthorize("hasRole('OWNER')")
public class AdminRetailerController {
    private final RetailerService svc;

    public AdminRetailerController(RetailerService svc) { this.svc = svc; }

    @GetMapping
    @PreAuthorize("hasAnyRole('OWNER','FARM_STAFF')")
    public List<RetailerService.Retailer> list() { return svc.list(); }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyRole('OWNER','FARM_STAFF')")
    public RetailerService.Retailer get(@PathVariable long id) { return svc.get(id); }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public RetailerService.Retailer create(@Valid @RequestBody RetailerService.RetailerReq r) {
        return svc.create(r, AuthUser.current().id());
    }

    @PutMapping("/{id}")
    public Map<String, Object> update(@PathVariable long id, @Valid @RequestBody RetailerService.RetailerReq r) {
        return svc.update(id, r, AuthUser.current().id());
    }

    @GetMapping("/{id}/service-areas")
    public List<Map<String, Object>> areas(@PathVariable long id) { return svc.areas(id); }

    @PutMapping("/{id}/service-areas")
    public List<Map<String, Object>> replaceAreas(@PathVariable long id, @Valid @RequestBody List<RetailerService.Area> areas) {
        return svc.replaceAreas(id, areas, AuthUser.current().id());
    }

    @GetMapping("/{id}/users")
    public List<Map<String, Object>> users(@PathVariable long id) { return svc.users(id); }

    @PostMapping("/{id}/users")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> addUser(@PathVariable long id, @Valid @RequestBody RetailerService.UserReq r) {
        return svc.addUser(id, r, AuthUser.current().id());
    }
}
