package com.edids.request;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

public class BatchRequestControllers {

    @RestController
    @RequestMapping("/api/v1/retailer/batch-requests")
    public static class Retailer {
        private final BatchRequestService svc;
        public Retailer(BatchRequestService svc) { this.svc = svc; }

        @GetMapping
        public List<BatchRequestService.Request> list(@RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(AuthUser.current().requireRetailer(), null, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public BatchRequestService.Request get(@PathVariable long id) { return svc.getForRetailer(id, AuthUser.current().requireRetailer()); }

        @PostMapping
        @ResponseStatus(HttpStatus.CREATED)
        public BatchRequestService.Request create(@Valid @RequestBody BatchRequestService.CreateReq r) { return svc.create(r, AuthUser.current()); }

        @PostMapping("/{id}/withdraw")
        public BatchRequestService.Request withdraw(@PathVariable long id) { return svc.withdraw(id, AuthUser.current()); }
    }

    /** Farm staff can read the requests to pack the eggs; only the owner answers them. */
    @RestController
    @RequestMapping("/api/v1/admin/batch-requests")
    public static class Admin {
        private final BatchRequestService svc;
        public Admin(BatchRequestService svc) { this.svc = svc; }

        @GetMapping
        public List<BatchRequestService.Request> list(@RequestParam(required = false) Long retailerId, @RequestParam(required = false) String status,
                                                      @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(retailerId, status, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public BatchRequestService.Request get(@PathVariable long id) { return svc.get(id); }

        @PostMapping("/{id}/accept")
        @PreAuthorize("hasRole('OWNER')")
        public BatchRequestService.Request accept(@PathVariable long id, @Valid @RequestBody BatchRequestService.AcceptReq r) {
            return svc.accept(id, r, AuthUser.current());
        }

        @PostMapping("/{id}/reject")
        @PreAuthorize("hasRole('OWNER')")
        public BatchRequestService.Request reject(@PathVariable long id, @Valid @RequestBody BatchRequestService.RejectReq r) {
            return svc.reject(id, r.reason(), AuthUser.current());
        }
    }
}
