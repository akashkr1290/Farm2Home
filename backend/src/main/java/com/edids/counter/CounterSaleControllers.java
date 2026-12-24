package com.edids.counter;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;

public class CounterSaleControllers {

    @RestController
    @RequestMapping("/api/v1/retailer/counter-sales")
    public static class Retailer {
        private final CounterSaleService svc;
        public Retailer(CounterSaleService svc) { this.svc = svc; }

        @GetMapping("/offers")
        public List<CounterSaleService.Offer> offers() { return svc.offers(AuthUser.current().requireRetailer()); }

        @PostMapping
        @ResponseStatus(HttpStatus.CREATED)
        public CounterSaleService.Sale sell(@RequestHeader(name = "Idempotency-Key", required = false) String key,
                                            @Valid @RequestBody CounterSaleService.SaleReq r) {
            AuthUser u = AuthUser.current();
            return svc.sell(u.requireRetailer(), key, r, u.id());
        }

        @GetMapping
        public List<CounterSaleService.Sale> list(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                  @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                                  @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(AuthUser.current().requireRetailer(), from, to, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public CounterSaleService.Sale get(@PathVariable long id) { return svc.get(id, AuthUser.current().requireRetailer()); }

        @PostMapping("/{id}/cancel")
        public CounterSaleService.Sale cancel(@PathVariable long id, @Valid @RequestBody CounterSaleService.CancelReq r) {
            AuthUser u = AuthUser.current();
            return svc.cancel(id, u.requireRetailer(), r.reason(), u.id());
        }
    }

    @RestController
    @RequestMapping("/api/v1/admin/counter-sales")
    @PreAuthorize("hasRole('OWNER')")
    public static class Admin {
        private final CounterSaleService svc;
        public Admin(CounterSaleService svc) { this.svc = svc; }

        @GetMapping
        public List<CounterSaleService.Sale> list(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                  @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                                  @RequestParam(required = false) Long retailerId,
                                                  @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(retailerId, from, to, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public CounterSaleService.Sale get(@PathVariable long id) { return svc.get(id, null); }
    }
}
