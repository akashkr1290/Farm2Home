package com.edids.cash;

import com.edids.cash.ShopLedger.Account;
import com.edids.common.Page;
import com.edids.photo.PhotoService;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.Duration;
import java.util.List;

public class ShopCashControllers {

    @RestController
    @RequestMapping("/api/v1/retailer/cash")
    public static class Retailer {
        private final ShopCashService svc;
        private final ShopLedger ledger;
        private final ShopCutService cuts;
        public Retailer(ShopCashService svc, ShopLedger ledger, ShopCutService cuts) { this.svc = svc; this.ledger = ledger; this.cuts = cuts; }

        @GetMapping
        public ShopCashService.Shop mine() { return svc.shop(AuthUser.current().requireRetailer()); }

        @GetMapping("/entries")
        public List<ShopLedger.Entry> entries(@RequestParam(defaultValue = "CASH") Account account, @RequestParam(required = false) Integer page,
                                              @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return ledger.entries(account, AuthUser.current().requireRetailer(), l, Page.offset(page, l));
        }

        @GetMapping("/cut")
        public ShopCutService.Cut cut() { return cuts.get(AuthUser.current().requireRetailer()); }

        @GetMapping("/handovers")
        public List<ShopCashService.Handover> handovers(@RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.handovers(AuthUser.current().requireRetailer(), l, Page.offset(page, l));
        }

        @PostMapping("/handovers")
        @ResponseStatus(HttpStatus.CREATED)
        public ShopCashService.Handover give(@RequestHeader(name = "Idempotency-Key", required = false) String key,
                                             @Valid @RequestBody ShopCashService.GiveReq r) {
            AuthUser u = AuthUser.current();
            return svc.give(u.requireRetailer(), key, r, u.id());
        }

        @PostMapping(value = "/handovers/{id}/photo", consumes = "image/*")
        public ShopCashService.Handover photo(@PathVariable long id, @RequestBody byte[] photo) {
            return svc.addPhoto(id, AuthUser.current().requireRetailer(), photo);
        }

        @GetMapping("/handovers/{id}/photo")
        public ResponseEntity<byte[]> photo(@PathVariable long id) { return image(svc.photo(id, AuthUser.current().requireRetailer())); }
    }

    @RestController
    @RequestMapping("/api/v1/admin/cash")
    @PreAuthorize("hasRole('OWNER')")
    public static class Admin {
        private final ShopCashService svc;
        private final ShopLedger ledger;
        private final ShopCutService cuts;
        public Admin(ShopCashService svc, ShopLedger ledger, ShopCutService cuts) { this.svc = svc; this.ledger = ledger; this.cuts = cuts; }

        @GetMapping
        public ShopCashService.Overview overview() { return svc.overview(); }

        @GetMapping("/shops/{retailerId}")
        public ShopCashService.Shop shop(@PathVariable long retailerId) { return svc.shop(retailerId); }

        @GetMapping("/shops/{retailerId}/entries")
        public List<ShopLedger.Entry> entries(@PathVariable long retailerId, @RequestParam(defaultValue = "CASH") Account account,
                                              @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return ledger.entries(account, retailerId, l, Page.offset(page, l));
        }

        @GetMapping("/shops/{retailerId}/handovers")
        public List<ShopCashService.Handover> handovers(@PathVariable long retailerId, @RequestParam(required = false) Integer page,
                                                        @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.handovers(retailerId, l, Page.offset(page, l));
        }

        @GetMapping("/shops/{retailerId}/cut")
        public ShopCutService.Cut cut(@PathVariable long retailerId) { return cuts.get(retailerId); }

        @PutMapping("/shops/{retailerId}/cut")
        @PreAuthorize("hasRole('ADMIN')")
        public ShopCutService.Cut setCut(@PathVariable long retailerId, @Valid @RequestBody ShopCutService.CutReq r) {
            return cuts.set(retailerId, r, AuthUser.current().id());
        }

        @PostMapping("/shops/{retailerId}/cut/paid")
        @ResponseStatus(HttpStatus.CREATED)
        public ShopCutService.Cut cutPaid(@PathVariable long retailerId, @RequestHeader(name = "Idempotency-Key", required = false) String key,
                                          @Valid @RequestBody ShopCashService.GiveReq r) {
            return cuts.pay(retailerId, key, r, AuthUser.current().id());
        }

        @PostMapping("/shops/{retailerId}/received")
        @ResponseStatus(HttpStatus.CREATED)
        public ShopCashService.Handover received(@PathVariable long retailerId, @RequestHeader(name = "Idempotency-Key", required = false) String key,
                                                 @Valid @RequestBody ShopCashService.GiveReq r) {
            return svc.takenByOwner(retailerId, key, r, AuthUser.current().id());
        }

        @PostMapping("/handovers/{id}/decide")
        public ShopCashService.Handover decide(@PathVariable long id, @Valid @RequestBody ShopCashService.DecideReq r) {
            return svc.decide(id, r, AuthUser.current().id());
        }

        @GetMapping("/handovers/{id}/photo")
        public ResponseEntity<byte[]> photo(@PathVariable long id) { return image(svc.photo(id, null)); }
    }

    private static ResponseEntity<byte[]> image(PhotoService.Photo p) {
        return ResponseEntity.ok().contentType(p.type()).cacheControl(CacheControl.maxAge(Duration.ofHours(1)).cachePrivate()).body(p.bytes());
    }
}
