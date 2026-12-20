package com.edids.dispatch;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

public class DispatchControllers {

    @RestController
    @RequestMapping("/api/v1/admin/dispatches")
    public static class Admin {
        private final DispatchService svc;
        public Admin(DispatchService svc) { this.svc = svc; }

        @GetMapping
        public List<DispatchService.Dispatch> list(@RequestParam(required = false) Long retailerId,
                                                   @RequestParam(required = false) String status,
                                                   @RequestParam(required = false) Integer page,
                                                   @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(retailerId, status, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public DispatchService.Dispatch get(@PathVariable long id) { return svc.get(id); }

        @PostMapping
        @ResponseStatus(HttpStatus.CREATED)
        public DispatchService.Dispatch create(@Valid @RequestBody DispatchService.CreateReq r) {
            return svc.create(r, AuthUser.current().id());
        }

        @PostMapping("/{id}/dispatch")
        public DispatchService.Dispatch dispatch(@PathVariable long id) { return svc.dispatchDraft(id, AuthUser.current().id()); }

        @PostMapping("/{id}/cancel")
        public DispatchService.Dispatch cancel(@PathVariable long id) { return svc.cancel(id, AuthUser.current().id()); }

        @PostMapping("/{id}/resolve")
        @PreAuthorize("hasRole('OWNER')")
        public DispatchService.Dispatch resolve(@PathVariable long id, @Valid @RequestBody List<DispatchService.ResolveLine> lines) {
            return svc.resolve(id, lines, AuthUser.current().id());
        }
    }

    @RestController
    @RequestMapping("/api/v1/retailer/dispatches")
    public static class Retailer {
        private final DispatchService svc;
        public Retailer(DispatchService svc) { this.svc = svc; }

        @GetMapping
        public List<DispatchService.Dispatch> list(@RequestParam(required = false) String status,
                                                   @RequestParam(required = false) Integer page,
                                                   @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(AuthUser.current().requireRetailer(), status, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public DispatchService.Dispatch get(@PathVariable long id) {
            return svc.getForRetailer(id, AuthUser.current().requireRetailer());
        }

        @PostMapping("/{id}/receive")
        public DispatchService.Dispatch receive(@PathVariable long id, @Valid @RequestBody DispatchService.ReceiveReq r) {
            AuthUser u = AuthUser.current();
            return svc.receive(id, u.requireRetailer(), r, u.id());
        }
    }
}
