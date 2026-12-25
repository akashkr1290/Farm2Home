package com.edids.counter;

import com.edids.cash.ShopCutService;
import com.edids.cash.ShopLedger;
import com.edids.cash.ShopLedger.Account;
import com.edids.catalog.BaseUnit;
import com.edids.catalog.CatalogService;
import com.edids.common.ApiException;
import com.edids.common.BusinessDays;
import com.edids.inventory.InventoryService;
import com.edids.inventory.InventoryService.Allocation;
import com.edids.inventory.InventoryService.Ref;
import com.edids.notification.NotificationService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;

/** Sales at the shop's counter, from one egg to a party order. Prices come from the owner; the shop may give a discount. */
@Service
public class CounterSaleService {
    private static final String REF = "COUNTER_SALE";
    private final JdbcClient db;
    private final InventoryService inv;
    private final CatalogService catalog;
    private final NotificationService notify;
    private final BusinessDays days;
    private final ShopLedger ledger;
    private final ShopCutService cuts;

    public CounterSaleService(JdbcClient db, InventoryService inv, CatalogService catalog, NotificationService notify, BusinessDays days,
                              ShopLedger ledger, ShopCutService cuts) {
        this.db = db; this.inv = inv; this.catalog = catalog; this.notify = notify; this.days = days; this.ledger = ledger; this.cuts = cuts;
    }

    public record ItemReq(@NotNull Long productId, @NotBlank String saleUnit, @NotNull @Min(1) @Max(10_000) Integer unitCount) {}

    /** {@code expectedTotal} is what the shop saw; the sale is refused if a price has changed since. A bulk order needs a name and mobile. */
    public record SaleReq(@NotEmpty @Size(max = 40) List<@Valid ItemReq> items,
                          @DecimalMin("0") @Digits(integer = 8, fraction = 2) BigDecimal discount,
                          @NotNull BigDecimal expectedTotal,
                          @NotBlank @Pattern(regexp = "CASH|UPI") String payMode,
                          @Size(max = 100) String buyerName,
                          @Pattern(regexp = "[6-9][0-9]{9}") String buyerMobile,
                          boolean bulk) {}

    public record CancelReq(@NotBlank @Size(max = 200) String reason) {}

    public record Item(long productId, String productName, String saleUnit, int unitCount, int eggQty, BigDecimal unitPrice, BigDecimal lineTotal) {}

    /** Eggs of a variety left in the shop after the sale. */
    public record Left(long productId, String productName, int available, boolean low, BaseUnit baseUnit) {}

    public record Sale(long id, String saleNo, long retailerId, String shopName, String buyerName, String buyerMobile, BigDecimal itemsTotal,
                       BigDecimal discount, BigDecimal grandTotal, String payMode, boolean bulk, String status, String cancelReason, LocalDateTime createdAt,
                       boolean canCancel, List<Item> items, List<Left> left) {}

    /** What the shop can sell now: all varieties with their sizes and free eggs. */
    public record Offer(long productId, String name, String nameHi, String imageUrl, int availableEggs, BaseUnit baseUnit, List<CatalogService.ProductSize> sizes) {}

    public List<Offer> offers(long retailerId) {
        Map<Long, Integer> free = inv.availableByProduct(retailerId);
        return catalog.list(true).stream()
                .map(p -> new Offer(p.id(), p.name(), p.nameHi(), p.imageUrl(), free.getOrDefault(p.id(), 0), p.baseUnit(), p.sizes())).toList();
    }

    @Transactional
    public Sale sell(long retailerId, String idemKey, SaleReq r, long userId) {
        if (idemKey == null || idemKey.isBlank() || idemKey.length() > 64) throw ApiException.badRequest("Idempotency-Key header is required");
        var before = db.sql("SELECT id FROM counter_sales WHERE retailer_id = ? AND idempotency_key = ?").params(retailerId, idemKey)
                .query(Long.class).optional();
        if (before.isPresent()) return get(before.get(), retailerId);

        if (r.bulk() && (blankToNull(r.buyerName()) == null || r.buyerMobile() == null))
            throw ApiException.badRequest("Write the name and mobile number for a bulk order");
        record Line(CatalogService.Product product, CatalogService.ProductSize size) {}
        Map<Line, Integer> units = new LinkedHashMap<>();
        Map<Long, Integer> eggs = new TreeMap<>(); // all sizes of a variety use the same eggs
        BigDecimal total = BigDecimal.ZERO;
        for (ItemReq i : r.items()) {
            CatalogService.Product p = catalog.get(i.productId());
            CatalogService.ProductSize s = p.sizes().stream().filter(x -> x.saleUnit().equals(i.saleUnit())).findFirst()
                    .filter(x -> "ACTIVE".equals(p.status()))
                    .orElseThrow(() -> ApiException.unprocessable("SIZE_NOT_SOLD", p.name() + " is not sold in this size now"));
            units.merge(new Line(p, s), i.unitCount(), Integer::sum);
            eggs.merge(p.id(), i.unitCount() * s.unitSize(), Integer::sum);
            total = total.add(s.price().multiply(BigDecimal.valueOf(i.unitCount())));
        }
        BigDecimal discount = r.discount() == null ? BigDecimal.ZERO : r.discount();
        if (discount.compareTo(total) > 0) throw ApiException.badRequest("The discount is more than the bill");
        BigDecimal grand = total.subtract(discount);
        if (grand.compareTo(r.expectedTotal()) != 0)
            throw ApiException.conflict("PRICE_CHANGED", "The price has changed. The total is now ₹" + grand.toPlainString());
        if (!inv.lockAndCheck(retailerId, eggs)) throw ApiException.conflict("INSUFFICIENT_STOCK", "There is not enough stock for this sale");

        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO counter_sales (sale_no, retailer_id, buyer_name, buyer_mobile, items_total, discount, grand_total, pay_mode, bulk, idempotency_key, sold_by)
                VALUES (LEFT(UUID(), 20),?,?,?,?,?,?,?,?,?,?)""")
                .params(retailerId, blankToNull(r.buyerName()), r.buyerMobile(), total, discount, grand, r.payMode(), r.bulk(), idemKey, userId).update(kh);
        long id = kh.getKey().longValue();
        db.sql("UPDATE counter_sales SET sale_no = ? WHERE id = ?").params(String.format("CS-%05d", id), id).update();
        units.forEach((l, n) -> {
            int qty = n * l.size().unitSize();
            var ik = new GeneratedKeyHolder();
            db.sql("""
                    INSERT INTO counter_sale_items (sale_id, product_id, product_name, sale_unit, unit_count, egg_qty, unit_price, line_total)
                    VALUES (?,?,?,?,?,?,?,?)""")
                    .params(id, l.product().id(), l.product().name(), l.size().saleUnit(), n, qty, l.size().price(),
                            l.size().price().multiply(BigDecimal.valueOf(n))).update(ik);
            List<Allocation> from = inv.reserve(retailerId, l.product().id(), qty, Ref.of(REF, id), userId);
            if (from == null) throw new IllegalStateException("Stock changed under lock"); // cannot happen: rows are locked
            inv.sell(from, Ref.of(REF, id), userId);
            for (Allocation a : from)
                db.sql("INSERT INTO counter_sale_batches (sale_item_id, retailer_inventory_id, batch_id, qty) VALUES (?,?,?,?)")
                        .params(ik.getKey().longValue(), a.retailerInventoryId(), a.batchId(), a.qty()).update();
        });
        Sale s = get(id, retailerId);
        if ("CASH".equals(r.payMode())) ledger.add(Account.CASH, retailerId, "COUNTER", grand, id, s.saleNo());
        cuts.counterSale(id, retailerId, s.saleNo());
        if (discount.signum() > 0)
            notify.toOwners("PAYMENT_DISCOUNT", s.shopName() + " gave ₹" + discount.toPlainString() + " discount",
                    s.saleNo() + ": ₹" + total.toPlainString() + " sold for ₹" + grand.toPlainString(), REF, id);
        return s;
    }

    /** A wrong entry can be taken back on the same day; the eggs return to the shop's stock. */
    @Transactional
    public Sale cancel(long id, long retailerId, String reason, long userId) {
        db.sql("SELECT id FROM counter_sales WHERE id = ? FOR UPDATE").param(id).query(Long.class).optional();
        Sale s = get(id, retailerId);
        if (!s.canCancel()) throw ApiException.conflict("CANNOT_CANCEL", "Only a sale of today can be cancelled, and only once");
        List<Allocation> from = db.sql("""
                SELECT b.retailer_inventory_id, b.batch_id, i.product_id, b.qty
                FROM counter_sale_batches b JOIN counter_sale_items i ON i.id = b.sale_item_id WHERE i.sale_id = ?""").param(id).query(Allocation.class).list();
        inv.takeBack(from, Ref.of(REF, id), reason, userId);
        db.sql("UPDATE counter_sales SET status = 'CANCELLED', cancel_reason = ?, cancelled_at = NOW(3) WHERE id = ?").params(reason.trim(), id).update();
        ledger.takeBack(Account.CASH, "COUNTER", id, "COUNTER_CANCELLED");
        ledger.takeBack(Account.CUT, "COUNTER", id, "COUNTER_CANCELLED");
        notify.toOwners("PAYMENT_SALE_CANCELLED", s.shopName() + " cancelled a counter sale",
                s.saleNo() + " · ₹" + s.grandTotal().toPlainString() + " · " + reason.trim(), REF, id);
        return get(id, retailerId);
    }

    // ------------------------------------------------------------------ queries
    record Row(long id, String saleNo, long retailerId, String shopName, String buyerName, String buyerMobile, BigDecimal itemsTotal,
               BigDecimal discount, BigDecimal grandTotal, String payMode, boolean bulk, String status, String cancelReason, LocalDateTime createdAt) {}

    private static final String VIEW = """
            SELECT s.id, s.sale_no, s.retailer_id, r.shop_name, s.buyer_name, s.buyer_mobile, s.items_total, s.discount, s.grand_total, s.pay_mode, s.bulk,
                   s.status, s.cancel_reason, s.created_at
            FROM counter_sales s JOIN retailers r ON r.id = s.retailer_id
            """;

    public Sale get(long id, Long retailerId) {
        Row r = db.sql(VIEW + "WHERE s.id = ?").param(id).query(Row.class).optional()
                .filter(x -> retailerId == null || x.retailerId() == retailerId).orElseThrow(() -> ApiException.notFound("Sale"));
        List<Item> items = items(List.of(id)).getOrDefault(id, List.of());
        Map<Long, Integer> free = inv.availableByProduct(r.retailerId());
        Map<Long, Left> left = new LinkedHashMap<>();
        for (Item i : items) {
            int n = free.getOrDefault(i.productId(), 0);
            CatalogService.Product p = catalog.get(i.productId());
            left.putIfAbsent(p.id(), new Left(p.id(), p.name(), n, n < p.lowStockThreshold(), p.baseUnit()));
        }
        return view(r, items, List.copyOf(left.values()));
    }

    /** Newest first, for days in the business time zone. */
    public List<Sale> list(Long retailerId, LocalDate from, LocalDate to, int limit, int offset) {
        List<Row> rows = db.sql(VIEW + """
                WHERE (:r IS NULL OR s.retailer_id = :r) AND s.created_at >= :f AND s.created_at < :t ORDER BY s.id DESC LIMIT :l OFFSET :o""")
                .param("r", retailerId).param("f", days.start(from)).param("t", days.start(to.plusDays(1))).param("l", limit).param("o", offset)
                .query(Row.class).list();
        if (rows.isEmpty()) return List.of();
        Map<Long, List<Item>> items = items(rows.stream().map(Row::id).toList());
        return rows.stream().map(r -> view(r, items.getOrDefault(r.id(), List.of()), null)).toList();
    }

    private Map<Long, List<Item>> items(List<Long> saleIds) {
        Map<Long, List<Item>> m = new HashMap<>();
        db.sql("""
                SELECT sale_id, product_id, product_name, sale_unit, unit_count, egg_qty, unit_price, line_total
                FROM counter_sale_items WHERE sale_id IN (:ids) ORDER BY id""").param("ids", saleIds)
                .query(rs -> {
                    m.computeIfAbsent(rs.getLong(1), k -> new ArrayList<>()).add(new Item(rs.getLong(2), rs.getString(3), rs.getString(4),
                            rs.getInt(5), rs.getInt(6), rs.getBigDecimal(7), rs.getBigDecimal(8)));
                });
        return m;
    }

    private Sale view(Row r, List<Item> items, List<Left> left) {
        boolean today = !r.createdAt().isBefore(days.start(days.today()));
        return new Sale(r.id(), r.saleNo(), r.retailerId(), r.shopName(), r.buyerName(), r.buyerMobile(), r.itemsTotal(), r.discount(),
                r.grandTotal(), r.payMode(), r.bulk(), r.status(), r.cancelReason(), r.createdAt(), today && "DONE".equals(r.status()), items, left);
    }

    private static String blankToNull(String s) { return s == null || s.isBlank() ? null : s.trim(); }
}
