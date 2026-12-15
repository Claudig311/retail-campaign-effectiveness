-- 1. Reach by campaign type
SELECT
    c.description                                      AS campaign_type,
    COUNT(DISTINCT c.campaign)                         AS n_campaigns,
    COUNT(*)                                           AS assignments,
    COUNT(DISTINCT ch.household_key)                   AS unique_households,
    ROUND(COUNT(*) / COUNT(DISTINCT c.campaign), 0)    AS avg_households_per_campaign
FROM campaigns c
JOIN campaign_households ch ON c.campaign = ch.campaign
GROUP BY c.description
ORDER BY assignments DESC;

-- 2. Redemption rate by campaign
WITH targeted AS (
    SELECT campaign, COUNT(DISTINCT household_key) AS n_targeted
    FROM campaign_households
    GROUP BY campaign
),
redeemed AS (
    SELECT campaign,
           COUNT(DISTINCT household_key) AS n_redeemers,
           COUNT(*)                      AS n_redemptions
    FROM coupon_redemptions
    GROUP BY campaign
)
SELECT
    c.campaign,
    c.description                          AS campaign_type,
    c.end_day - c.start_day                AS duration_days,
    COALESCE(t.n_targeted, 0)              AS n_targeted,
    COALESCE(r.n_redeemers, 0)             AS n_redeemers,
    COALESCE(r.n_redemptions, 0)           AS n_redemptions,
    ROUND(100.0 * COALESCE(r.n_redeemers, 0) / NULLIF(t.n_targeted, 0), 1) AS redemption_rate_pct
FROM campaigns c
LEFT JOIN targeted t ON c.campaign = t.campaign
LEFT JOIN redeemed r ON c.campaign = r.campaign
ORDER BY c.campaign;

-- 3. Redemption rate by campaign type
WITH household_campaign AS (
    SELECT DISTINCT ch.household_key, ch.campaign, c.description AS campaign_type
    FROM campaign_households ch
    JOIN campaigns c ON ch.campaign = c.campaign
),
redeemers AS (
    SELECT DISTINCT household_key, campaign FROM coupon_redemptions
)
SELECT
    hc.campaign_type,
    COUNT(*)                                        AS assignments,
    COUNT(r.household_key)                          AS assignments_with_redemption,
    ROUND(100.0 * COUNT(r.household_key) / COUNT(*), 1) AS redemption_rate_pct
FROM household_campaign hc
LEFT JOIN redeemers r
       ON hc.household_key = r.household_key AND hc.campaign = r.campaign
GROUP BY hc.campaign_type
ORDER BY redemption_rate_pct DESC;

-- 4. Redemptions by households not assigned to that campaign
SELECT COUNT(*) AS redemptions_without_assignment
FROM coupon_redemptions r
LEFT JOIN campaign_households ch
       ON r.household_key = ch.household_key AND r.campaign = ch.campaign
WHERE ch.household_key IS NULL;

-- 5. Redemption rate among targeted households, by RFM segment
WITH targeted_households AS (
    SELECT DISTINCT household_key FROM campaign_households
),
redeeming_households AS (
    SELECT DISTINCT household_key FROM coupon_redemptions
)
SELECT
    s.segment,
    COUNT(*)                                             AS targeted_households,
    COUNT(r.household_key)                               AS redeeming_households,
    ROUND(100.0 * COUNT(r.household_key) / COUNT(*), 1)  AS pct_redeeming
FROM targeted_households t
JOIN rfm_segments s              ON t.household_key = s.household_key
LEFT JOIN redeeming_households r ON t.household_key = r.household_key
GROUP BY s.segment
ORDER BY pct_redeeming DESC;

-- 6. Export campaign-level results for the dashboard
COPY (
    WITH targeted AS (SELECT campaign, COUNT(DISTINCT household_key) AS n_targeted FROM campaign_households GROUP BY campaign),
         redeemed AS (SELECT campaign, COUNT(DISTINCT household_key) AS n_redeemers, COUNT(*) AS n_redemptions FROM coupon_redemptions GROUP BY campaign)
    SELECT c.campaign, c.description AS campaign_type, c.start_day, c.end_day,
           COALESCE(t.n_targeted, 0) AS n_targeted, COALESCE(r.n_redeemers, 0) AS n_redeemers,
           COALESCE(r.n_redemptions, 0) AS n_redemptions
    FROM campaigns c
    LEFT JOIN targeted t ON c.campaign = t.campaign
    LEFT JOIN redeemed r ON c.campaign = r.campaign
) TO 'data/processed/campaign_reach.csv' (HEADER, DELIMITER ',');
