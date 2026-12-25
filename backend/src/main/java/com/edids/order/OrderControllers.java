package com.edids.order;

import com.edids.common.ApiException;
import com.edids.common.Page;
import com.edids.common.SettingsService;
import com.edids.payment.PaymentService;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

public class OrderControllers {

    @RestController
    @RequestMapping("/api/v1/customer")
    public static class Customer {
        private final OrderService orders;
        private final OrderPlacement placement;
        private final org.springframework.jdbc.core.simple.JdbcClient db;

        public Customer(OrderService orders, OrderPlacement placement, org.springframework.jdbc.core.simple.JdbcClient db) {
            this.orders = orders; this.placement = placement; this.db = db;
        }

        @GetMapping("/availability")
        public OrderDtos.Availability availability(@RequestParam(required = false) Long addressId,
                                                   @RequestParam(required = false) Double lat,
                                                   @RequestParam(required = false) Double lng,
                                                   @RequestParam(required = false) String pincode,
                                                   @RequestParam(required = false) Long retailerId) {
            if (addressId != null) {
                var a = orders.address(AuthUser.current().id(), addressId);
                return orders.availability(a.latitude().doubleValue(), a.longitude().doubleValue(), retailerId);
            }
            if (lat == null || lng == null)
                throw ApiException.badRequest("Give addressId, or lat and lng");
            return orders.availability(lat, lng, retailerId);
        }

        /** Shops that deliver to the address, nearest first. */
        @GetMapping("/shops")
        public List<OrderDtos.Shop> shops(@RequestParam long addressId) {
            var a = orders.address(AuthUser.current().id(), addressId);
            return orders.shops(a.latitude().doubleValue(), a.longitude().doubleValue());
        }

        @PostMapping("/orders")
        @ResponseStatus(HttpStatus.CREATED)
        public OrderDtos.Order place(@RequestHeader("Idempotency-Key") String key, @Valid @RequestBody OrderDtos.PlaceReq r) {
            return placement.place(AuthUser.current().id(), key, r);
        }

        @GetMapping("/orders")
        public List<Map<String, Object>> list(@RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return orders.search(AuthUser.current().id(), null, null, null, null, null, null, l, Page.offset(page, l));
        }

        @GetMapping("/orders/{id}")
        public OrderDtos.Order get(@PathVariable long id) { return orders.getForCustomer(id, AuthUser.current().id()); }

        @PostMapping("/orders/{id}/cancel")
        public OrderDtos.Order cancel(@PathVariable long id, @Valid @RequestBody OrderDtos.ReasonReq r) {
            return orders.customerCancel(id, r.reason(), AuthUser.current().id());
        }
    }

    @RestController
    @RequestMapping("/api/v1/retailer/orders")
    public static class Retailer {
        private final OrderService orders;
        private final PaymentService payments;
        private final SettingsService settings;

        public Retailer(OrderService orders, PaymentService payments, SettingsService settings) {
            this.orders = orders; this.payments = payments; this.settings = settings;
        }

        @GetMapping
        public List<Map<String, Object>> list(@RequestParam(required = false) String status,
                                              @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                              @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                              @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return orders.search(null, AuthUser.current().requireRetailer(), status, from, to, null, null, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public OrderDtos.Order get(@PathVariable long id) { return orders.getForRetailer(id, AuthUser.current().requireRetailer()); }

        @PostMapping("/{id}/accept")
        public OrderDtos.Order accept(@PathVariable long id) { return orders.retailerAccept(id, AuthUser.current()); }

        @PostMapping("/{id}/status")
        public OrderDtos.Order status(@PathVariable long id, @Valid @RequestBody OrderDtos.StatusReq r) {
            try {
                return orders.retailerStatus(id, r, AuthUser.current());
            } catch (ApiException e) {
                if (OrderService.WRONG_OTP.equals(e.code())) orders.countWrongOtp(id);
                throw e;
            }
        }

        @PostMapping(value = "/{id}/delivery-photo", consumes = "image/*")
        public OrderDtos.Order photo(@PathVariable long id, @RequestBody byte[] photo) {
            return orders.deliveryPhoto(id, photo, AuthUser.current());
        }

        @PostMapping("/{id}/cannot-fulfil")
        public ResponseEntity<Void> cannot(@PathVariable long id, @Valid @RequestBody OrderDtos.ReasonReq r) {
            orders.cannotFulfil(id, r.reason(), AuthUser.current());
            return ResponseEntity.noContent().build();
        }

        @PostMapping("/{id}/cancel")
        public OrderDtos.Order cancel(@PathVariable long id, @Valid @RequestBody OrderDtos.ShopCancelReq r) {
            return orders.retailerCancel(id, r, AuthUser.current());
        }

        @PostMapping("/{id}/cod-collection")
        public OrderDtos.Order cod(@PathVariable long id, @Valid @RequestBody OrderDtos.CodReq r) {
            AuthUser u = AuthUser.current();
            payments.collectCod(u.requireRetailer(), id, r.amount(), r.mode() == null ? "CASH" : r.mode(), u.id(),
                    settings.bool("unpaid_online_convert_to_cod", true));
            return orders.getForRetailer(id, u.requireRetailer());
        }
    }

    @RestController
    @RequestMapping("/api/v1/admin/orders")
    public static class Admin {
        private final OrderService orders;
        public Admin(OrderService orders) { this.orders = orders; }

        @GetMapping
        public List<Map<String, Object>> search(@RequestParam(required = false) Long retailerId, @RequestParam(required = false) String status,
                                                @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                                @RequestParam(required = false) String pincode, @RequestParam(required = false) String q,
                                                @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return orders.search(null, retailerId, status, from, to, pincode, q, l, Page.offset(page, l));
        }

        @GetMapping("/{id}")
        public OrderDtos.Order get(@PathVariable long id) { return orders.get(id); }

        @GetMapping("/{id}/eligible-retailers")
        public List<Map<String, Object>> eligible(@PathVariable long id) { return orders.eligibleForReassign(id); }

        @PostMapping("/{id}/reassign")
        @PreAuthorize("hasRole('OWNER')")
        public OrderDtos.Order reassign(@PathVariable long id, @Valid @RequestBody OrderDtos.ReassignReq r) {
            return orders.reassign(id, r.retailerId(), r.reason(), AuthUser.current().id());
        }

        @PostMapping("/{id}/complete")
        @PreAuthorize("hasRole('OWNER')")
        public OrderDtos.Order complete(@PathVariable long id, @Valid @RequestBody OrderDtos.ReasonReq r) {
            return orders.ownerComplete(id, r.reason(), AuthUser.current().id());
        }

        @PostMapping("/{id}/cancel")
        @PreAuthorize("hasRole('OWNER')")
        public OrderDtos.Order cancel(@PathVariable long id, @Valid @RequestBody OrderDtos.ReasonReq r) {
            return orders.ownerCancel(id, r.reason(), AuthUser.current().id());
        }
    }
}
