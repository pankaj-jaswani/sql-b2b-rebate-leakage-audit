-- ============================================================================
-- Pre-Release B2B Trade-Rebate & Slab-Jump Audit Gate (PostgreSQL / T-SQL)
-- Audits .0M-.4M/month in distributor credit-note claims BEFORE settlement
-- ============================================================================

WITH claim_fingerprints AS (
    SELECT
        claim_id,
        entity_code,
        scheme_code,
        claim_period_ym,
        claimed_net_sales_usd,
        claimed_slab_rate_pct,
        claimed_payout_usd,
        COUNT(*) OVER (
            PARTITION BY entity_code, scheme_code, claim_period_ym, ROUND(claimed_payout_usd, 0)
        ) AS duplicate_fingerprint_cnt
    FROM trade_audit.staging_rebate_claims
),
ledger_verified AS (
    SELECT
        cf.*,
        COALESCE(l.reconciled_eligible_sales_usd, 0) AS ledger_eligible_sales_usd,
        s.authorized_slab_rate_pct,
        ROUND(COALESCE(l.reconciled_eligible_sales_usd, 0) * (s.authorized_slab_rate_pct / 100.0), 2) AS authorized_payout_usd
    FROM claim_fingerprints cf
    LEFT JOIN trade_audit.vw_reconciled_partner_eligible_sales l
      ON l.entity_code = cf.entity_code
     AND l.claim_period_ym = cf.claim_period_ym
     AND l.scheme_code = cf.scheme_code
    LEFT JOIN trade_audit.dim_scheme_slab_tiers s
      ON s.scheme_code = cf.scheme_code
     AND COALESCE(l.reconciled_eligible_sales_usd, 0) BETWEEN s.tier_min_usd AND s.tier_max_usd
)
SELECT
    claim_id,
    entity_code,
    scheme_code,
    claim_period_ym,
    claimed_payout_usd,
    authorized_payout_usd,
    ROUND(claimed_payout_usd - authorized_payout_usd, 2) AS excess_leakage_usd,
    CASE
        WHEN duplicate_fingerprint_cnt > 1 THEN 'HOLD_DUPLICATE_CLAIM'
        WHEN claimed_slab_rate_pct > authorized_slab_rate_pct THEN 'HOLD_UNAUTHORIZED_SLAB_JUMP'
        WHEN claimed_net_sales_usd > ledger_eligible_sales_usd * 1.01 THEN 'HOLD_UNRECONCILED_PRIMARY_RETURNS'
        ELSE 'PASS_AUTO_APPROVE'
    END AS audit_gate_status
FROM ledger_verified
WHERE duplicate_fingerprint_cnt > 1
   OR (claimed_payout_usd - authorized_payout_usd) > 50.00
ORDER BY excess_leakage_usd DESC;