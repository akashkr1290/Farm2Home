package com.edids.feedback;

import com.edids.common.Page;
import com.edids.order.OrderDtos;
import com.edids.order.OrderService;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;

public class FeedbackControllers {

    @RestController
    @RequestMapping("/api/v1/customer/orders/{id}/rating")
    public static class Customer {
        private final FeedbackService svc;
        private final OrderService orders;
        public Customer(FeedbackService svc, OrderService orders) { this.svc = svc; this.orders = orders; }

        @PostMapping
        public OrderDtos.Order rate(@PathVariable long id, @Valid @RequestBody FeedbackService.RatingReq r) {
            long me = AuthUser.current().id();
            svc.rate(id, me, r);
            return orders.getForCustomer(id, me);
        }
    }

    @RestController
    @RequestMapping("/api/v1/admin/feedback")
    @PreAuthorize("hasRole('OWNER')")
    public static class Admin {
        private final FeedbackService svc;
        public Admin(FeedbackService svc) { this.svc = svc; }

        @GetMapping("/shops")
        public List<FeedbackService.ShopRating> byShop(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                       @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
            return svc.byShop(from, to);
        }

        @GetMapping
        public FeedbackService.Summary list(@RequestParam(required = false) Long retailerId, @RequestParam(defaultValue = "false") boolean low,
                                            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.summary(retailerId, low, from, to, l, Page.offset(page, l));
        }
    }
}
