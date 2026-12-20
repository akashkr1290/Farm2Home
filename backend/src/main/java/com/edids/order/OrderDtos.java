package com.edids.order;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

public final class OrderDtos {
    private OrderDtos() {}

    public record ItemReq(@NotNull Long productId, @NotNull @Positive @Max(500) Integer unitCount) {}

    public record PlaceReq(@NotNull Long addressId,
                           @NotBlank @Pattern(regexp = "COD|ONLINE") String paymentMethod,
                           @NotEmpty @Size(max = 20) List<@Valid ItemReq> items) {}

    public record StatusReq(@NotBlank @Pattern(regexp = "PREPARING|OUT_FOR_DELIVERY|DELIVERED|DELIVERY_FAILED") String status,
                            @Pattern(regexp = "CUSTOMER_UNAVAILABLE|WRONG_ADDRESS|REFUSED|DAMAGED|OTHER") String failureReason,
                            @Size(max = 300) String remarks,
                            @Pattern(regexp = "^[0-9]{4}$") String deliveryCode) {}

    public record ReasonReq(@NotBlank @Size(max = 200) String reason) {}

    public record ReassignReq(@NotNull Long retailerId, @NotBlank @Size(max = 200) String reason) {}

    public record CodReq(@NotNull @DecimalMin("0.01") BigDecimal amount, @Pattern(regexp = "CASH|UPI_SHOP") String mode) {}

    public record Line(long productId, String productName, int unitCount, int eggQty, BigDecimal unitPrice, BigDecimal lineTotal) {}

    public record Event(String fromStatus, String toStatus, String changedByRole, String reason, LocalDateTime changedAt) {}

    public record Order(long id, String orderNo, long customerId, String customerName, String customerMobile,
                        String deliveryAddress, long retailerId, String shopName, String shopMobile,
                        String status, String paymentMethod, String paymentStatus, BigDecimal itemsTotal,
                        BigDecimal deliveryCharge, BigDecimal grandTotal, String deliveryCode, String cancelReason,
                        LocalDateTime confirmedAt, LocalDateTime deliveredAt, List<Line> items, List<Event> timeline) {}

    public record ProductAvailability(long productId, String name, String nameHi, String saleUnit, int unitSize, BigDecimal price,
                                      String imageUrl, int availableUnits, LocalDate collectionDate, LocalDate bestBeforeDate) {}

    public record Availability(boolean serviceable, Long retailerId, String shopName, Double distanceKm, String expectedDelivery,
                               BigDecimal minOrderValue, BigDecimal deliveryCharge, BigDecimal freeDeliveryAbove,
                               List<ProductAvailability> products, String message) {}
}
