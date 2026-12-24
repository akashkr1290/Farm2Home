package com.edids.complaint;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

public class ComplaintControllers {

    @RestController
    @RequestMapping("/api/v1/customer")
    public static class Customer {
        private final ComplaintService svc;
        public Customer(ComplaintService svc) { this.svc = svc; }

        @GetMapping("/complaints")
        public List<ComplaintService.Complaint> list(@RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(AuthUser.current().id(), null, null, null, l, Page.offset(page, l));
        }

        /** Sent before the complaint itself. */
        @PostMapping(value = "/orders/{id}/complaint-photo", consumes = "image/*")
        @ResponseStatus(HttpStatus.NO_CONTENT)
        public void photo(@PathVariable long id, @RequestBody byte[] photo) { svc.photo(id, photo, AuthUser.current().id()); }

        @PostMapping("/orders/{id}/complaint")
        @ResponseStatus(HttpStatus.CREATED)
        public ComplaintService.Complaint create(@PathVariable long id, @Valid @RequestBody ComplaintService.CreateReq r) {
            return svc.create(id, r, AuthUser.current().id());
        }
    }

    @RestController
    @RequestMapping("/api/v1/retailer/complaints")
    public static class Retailer {
        private final ComplaintService svc;
        public Retailer(ComplaintService svc) { this.svc = svc; }

        @GetMapping
        public List<ComplaintService.Complaint> list(@RequestParam(required = false) ComplaintService.Stage stage, @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(null, AuthUser.current().requireRetailer(), null, stage, l, Page.offset(page, l));
        }

        @GetMapping("/summary")
        public ComplaintService.Summary summary() { return svc.summary(AuthUser.current().requireRetailer()); }

        @GetMapping("/{id}")
        public ComplaintService.Complaint get(@PathVariable long id) { return svc.getForRetailer(id, AuthUser.current().requireRetailer()); }

        @PostMapping("/{id}/reply")
        public ComplaintService.Complaint reply(@PathVariable long id, @Valid @RequestBody ComplaintService.ReplyReq r) {
            return svc.reply(id, r.text(), AuthUser.current());
        }

        @PostMapping("/{id}/settle")
        public ComplaintService.Complaint settle(@PathVariable long id) { return svc.settle(id, AuthUser.current()); }
    }

    @RestController
    @RequestMapping("/api/v1/admin/complaints")
    @PreAuthorize("hasRole('OWNER')")
    public static class Admin {
        private final ComplaintService svc;
        public Admin(ComplaintService svc) { this.svc = svc; }

        @GetMapping
        public List<ComplaintService.Complaint> list(@RequestParam(required = false) String status, @RequestParam(required = false) ComplaintService.Stage stage,
                                                     @RequestParam(required = false) Integer page,
                                                     @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(null, null, status, stage, l, Page.offset(page, l));
        }

        @GetMapping("/summary")
        public ComplaintService.Summary summary() { return svc.summary(null); }

        @GetMapping("/{id}")
        public ComplaintService.Complaint get(@PathVariable long id) { return svc.get(id); }

        @PostMapping("/{id}/decide")
        public ComplaintService.Complaint decide(@PathVariable long id, @Valid @RequestBody ComplaintService.DecideReq r) {
            return svc.decide(id, r, AuthUser.current().id());
        }
    }
}
