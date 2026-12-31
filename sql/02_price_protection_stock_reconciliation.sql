-- ============================================================================
-- Gate 2: Distributor Price-Protection Opening Stock Verification
-- Blocks inflated stock claims following MRP / dealer-price revisions
-- ============================================================================

SELECT
    pp.claim_id,
    pp.entity_code,
    pp.sku_code,
    pp.price_drop_effective_date,
    pp.claimed_unsold_units,
    inv.ledger_closing_units AS system_verified_units,
    (pp.claimed_unsold_units - inv.ledger_closing_units) AS excess_claimed_units,
    ROUND((pp.claimed_unsold_units - inv.ledger_closing_units) * pp.per_unit_drop_usd, 2) AS blocked_overclaim_usd
FROM trade_audit.staging_price_protection_claims pp
JOIN commercial_bi.vw_daily_partner_sku_book_stock inv
  ON inv.entity_code = pp.entity_code
 AND inv.sku_code = pp.sku_code
 AND inv.stock_date = (pp.price_drop_effective_date - INTERVAL '1 day')
WHERE pp.claimed_unsold_units > inv.ledger_closing_units
ORDER BY blocked_overclaim_usd DESC;