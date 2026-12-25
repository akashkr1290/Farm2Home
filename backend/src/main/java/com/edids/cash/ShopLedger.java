package com.edids.cash;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;

/** Money between the shops and the owner, as rows that are only ever added. */
@Component
public class ShopLedger {
    /** CASH: the owner's money that is with the shop. CUT: the shop's share of its sales that the owner has to pay. */
    public enum Account { CASH, CUT }

    /** {@code left} is the balance after this row; mode, sent, note and photo are known for money given to the owner. */
    public record Entry(long id, String type, BigDecimal amount, BigDecimal left, Long refId, String refNo, String mode, BigDecimal sent,
                        String note, boolean hasPhoto, LocalDateTime createdAt) {}

    private final JdbcClient db;
    public ShopLedger(JdbcClient db) { this.db = db; }

    public void add(Account a, long retailerId, String type, BigDecimal amount, long refId, String refNo) {
        if (amount.signum() == 0) return;
        db.sql("INSERT INTO shop_ledger (account, retailer_id, type, amount, ref_id, ref_no) VALUES (?,?,?,?,?,?)")
                .params(a.name(), retailerId, type, amount, refId, refNo).update();
    }

    /** Takes an entry back. Nothing happens if it was never made, for example before this ledger existed. */
    public void takeBack(Account a, String type, long refId, String newType) {
        db.sql("""
                INSERT INTO shop_ledger (account, retailer_id, type, amount, ref_id, ref_no)
                SELECT account, retailer_id, ?, -amount, ref_id, ref_no FROM shop_ledger WHERE account = ? AND type = ? AND ref_id = ?""")
                .params(newType, a.name(), type, refId).update();
    }

    public BigDecimal balance(Account a, long retailerId) {
        return db.sql("SELECT COALESCE(SUM(amount), 0) FROM shop_ledger WHERE account = ? AND retailer_id = ?").params(a.name(), retailerId)
                .query(BigDecimal.class).single();
    }

    /** Newest first. */
    public List<Entry> entries(Account a, long retailerId, int limit, int offset) {
        return db.sql("""
                SELECT l.id, l.type, l.amount, l.bal AS `left`, l.ref_id, l.ref_no, h.mode, h.amount AS sent, h.owner_note AS note,
                       h.photo_file IS NOT NULL AS has_photo, l.created_at
                FROM (SELECT *, SUM(amount) OVER (ORDER BY id) AS bal FROM shop_ledger WHERE account = :a AND retailer_id = :r) l
                LEFT JOIN cash_handovers h ON l.account = 'CASH' AND l.type = 'HANDOVER' AND h.id = l.ref_id
                ORDER BY l.id DESC LIMIT :l OFFSET :o""")
                .param("a", a.name()).param("r", retailerId).param("l", limit).param("o", offset).query(Entry.class).list();
    }
}
