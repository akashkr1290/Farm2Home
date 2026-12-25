package com.edids.order;

import com.edids.catalog.BaseUnit;
import com.edids.catalog.CatalogService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.List;

public final class OrderDtos {
    private OrderDtos() {}

    /** Older apps send no {@code saleUnit}; they mean the main size of the variety. */
    public record ItemReq(@NotNull Long productId,
                          @Pattern(regexp = CatalogService.UNITS) String saleUnit,
                          @NotNull @Positive @Max(500) Integer unitCount) {}

    /** {@code expectedDeliveryCharge} is what the customer saw; the order is refused if it has changed since.
     * {@code retailerId} is the shop the customer chose; without it the nearest shop with enough stock gets the order. */
    public record PlaceReq(@NotNull Long addressId,
                           @NotBlank @Pattern(regexp = "COD|ONLINE") String paymentMethod,
                           @NotEmpty @Size(max = 50) List<@Valid ItemReq> items,
                           BigDecimal expectedDeliveryCharge, Long retailerId) {}

    public record StatusReq(@NotBlank @Pattern(regexp = "PREPARING|OUT_FOR_DELIVERY|DELIVERED|DELIVERY_FAILED") String status,
                            @Pattern(regexp = "CUSTOMER_UNAVAILABLE|WRONG_ADDRESS|REFUSED|DAMAGED|OTHER") String failureReason,
                            @Size(max = 300) String remarks,
                            @Pattern(regexp = "^[0-9]{4}$") String deliveryCode) {}

    public record ReasonReq(@NotBlank @Size(max = 180) String reason) {}

    /** A note is needed only for {@link ShopCancelReason#OTHER}. */
    public record ShopCancelReq(@NotNull ShopCancelReason reason, @Size(max = 160) String note) {}

    /** Why a shop cancels an order. Eggs that are broken or missing must not be sold again. */
    public enum ShopCancelReason {
        EGGS_FINISHED("Eggs are finished", false), EGGS_BROKEN("Eggs are broken", false),
        CUSTOMER_ASKED("Customer asked to cancel", true), SHOP_CLOSING("Shop is closing", true), OTHER("Other reason", true);

        final String text;
        final boolean eggsSellable;

        ShopCancelReason(String text, boolean eggsSellable) { this.text = text; this.eggsSellable = eggsSellable; }
    }

    public record ReassignReq(@NotNull Long retailerId, @NotBlank @Size(max = 200) String reason) {}

    public record CodReq(@NotNull @DecimalMin("0.01") BigDecimal amount, @Pattern(regexp = "CASH|UPI_SHOP") String mode) {}

    public record Line(long productId, String productName, String saleUnit, int unitCount, int eggQty, BigDecimal unitPrice, BigDecimal lineTotal,
                       String imageUrl) {}

    public record Event(String fromStatus, String toStatus, String changedByRole, String reason, LocalDateTime changedAt) {}

    public record Order(long id, String orderNo, long customerId, String customerName, String customerMobile,
                        String deliveryAddress, long retailerId, String shopName, String shopMobile,
                        String status, String paymentMethod, String paymentStatus, BigDecimal itemsTotal,
                        BigDecimal deliveryCharge, BigDecimal grandTotal, String deliveryCode, String cancelReason,
                        LocalDateTime confirmedAt, LocalDateTime expectedAt, LocalDateTime deliveredAt, Long deliveryPhotoId, Integer rating, String ratingRemarks,
                        LocalDateTime supportUntil, Long complaintId,
                        List<Line> items, List<Event> timeline) {
        /** For the shop: never the OTP or the rating, and the contact details only while the order is recent. */
        Order forShop(String mobile, String address) {
            return new Order(id, orderNo, customerId, customerName, mobile, address, retailerId, shopName, shopMobile, status,
                    paymentMethod, paymentStatus, itemsTotal, deliveryCharge, grandTotal, null, cancelReason, confirmedAt, expectedAt, deliveredAt,
                    deliveryPhotoId, null, null, null, complaintId, items, timeline);
        }
    }

    /** Every size is served from the same {@code availableEggs}; the fields of the main size are for older apps. */
    public record ProductAvailability(long productId, String name, String nameHi, String saleUnit, int unitSize, BigDecimal price,
                                      String imageUrl, int availableUnits, LocalDate collectionDate, LocalDate bestBeforeDate,
                                      int availableEggs, List<CatalogService.ProductSize> sizes, BaseUnit baseUnit) {}

    /** A shop that delivers to the customer's address; {@code rating} is null before the first rating. */
    public record Shop(long retailerId, String shopName, String address, String mobile, BigDecimal latitude, BigDecimal longitude,
                       double distanceKm, String expectedDelivery, BigDecimal deliveryCharge, BigDecimal freeDeliveryAbove, BigDecimal minOrderValue,
                       LocalTime openingTime, LocalTime closingTime, boolean open, boolean inStock, Double rating) {}

    public record Availability(boolean serviceable, Long retailerId, String shopName, Double distanceKm, String expectedDelivery,
                               BigDecimal minOrderValue, BigDecimal deliveryCharge, BigDecimal freeDeliveryAbove,
                               LocalTime chargeFrom, LocalTime chargeUntil,
                               List<ProductAvailability> products, String message) {}
}
