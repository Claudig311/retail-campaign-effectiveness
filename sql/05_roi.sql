-- 1. Total discounts in the dataset (positive = money given away)
SELECT
    ROUND(-SUM(retail_disc), 0)       AS loyalty_discount,
    ROUND(-SUM(coupon_disc), 0)       AS coupon_discount,
    ROUND(-SUM(coupon_match_disc), 0) AS coupon_match_discount,
    COUNT(*) FILTER (WHERE coupon_disc < 0) AS lines_with_coupon
FROM transactions;

-- 2. Coupon cost by campaign: match each redemption to the purchase line it discounted
CREATE OR REPLACE TABLE coupon_cost AS
WITH matched_lines AS (
    SELECT DISTINCT
        r.campaign,
        t.household_key, t.basket_id, t.product_id, t.day,
        -t.coupon_disc       AS coupon_disc,
        -t.coupon_match_disc AS coupon_match_disc
    FROM coupon_redemptions r
    JOIN coupons c
      ON c.coupon_upc = r.coupon_upc
     AND c.campaign   = r.campaign
    JOIN transactions t
      ON t.household_key = r.household_key
     AND t.day           = r.day
     AND t.product_id    = c.product_id
    WHERE t.coupon_disc < 0
)
SELECT
    campaign,
    COUNT(*)                              AS coupon_lines,
    SUM(coupon_match_disc)                AS retailer_cost,
    SUM(coupon_disc + coupon_match_disc)  AS total_coupon_cost
FROM matched_lines
GROUP BY campaign;

-- Check: how much of all coupon discounts did we attribute to campaigns?
SELECT
    COUNT(*)                         AS campaigns_with_cost,
    SUM(coupon_lines)                AS matched_lines,
    ROUND(SUM(total_coupon_cost), 0) AS attributed_coupon_cost
FROM coupon_cost;


-- 3a. Campaign-level DiD with the alternative control (main version)
CREATE OR REPLACE TABLE did_by_campaign_alt AS
SELECT
    campaign, campaign_type, dur,
    COUNT(*)          FILTER (WHERE grp = 'treated') AS n_treated,
    AVG(pre_daily)    FILTER (WHERE grp = 'treated') AS treated_pre,
    AVG(during_daily) FILTER (WHERE grp = 'treated') AS treated_during,
    AVG(pre_daily)    FILTER (WHERE grp = 'control') AS control_pre,
    AVG(during_daily) FILTER (WHERE grp = 'control') AS control_during
FROM did_panel_alt
GROUP BY campaign, campaign_type, dur;

-- 3b. ROI by campaign (assumption: 25% gross margin on incremental sales)
CREATE OR REPLACE TABLE campaign_roi AS
WITH params AS (SELECT 0.25 AS gross_margin)
SELECT
    d.campaign,
    d.campaign_type,
    d.n_treated,
    ((d.treated_during - d.treated_pre) - (d.control_during - d.control_pre)) * d.dur * d.n_treated AS incremental_sales,
    ((d.treated_during - d.treated_pre) - (d.control_during - d.control_pre)) * d.dur * d.n_treated
        * p.gross_margin                                         AS incremental_margin,
    COALESCE(c.retailer_cost, 0)                                 AS cost_min,
    COALESCE(c.total_coupon_cost, 0)                             AS cost_max
FROM did_by_campaign_alt d
CROSS JOIN params p
LEFT JOIN coupon_cost c ON d.campaign = c.campaign;

SELECT
    campaign, campaign_type, n_treated,
    ROUND(incremental_sales, 0)                 AS incremental_sales,
    ROUND(incremental_margin, 0)                AS incremental_margin,
    ROUND(cost_max, 0)                          AS cost_max,
    ROUND(incremental_margin - cost_max, 0)     AS net_result_worst,
    ROUND(incremental_margin - cost_min, 0)     AS net_result_best
FROM campaign_roi
ORDER BY net_result_worst DESC;

-- 3c. ROI by campaign type
SELECT
    campaign_type,
    COUNT(*)                                     AS n_campaigns,
    ROUND(SUM(incremental_sales), 0)             AS incremental_sales,
    ROUND(SUM(incremental_margin), 0)            AS incremental_margin,
    ROUND(SUM(cost_min), 0)                      AS cost_min,
    ROUND(SUM(cost_max), 0)                      AS cost_max,
    ROUND(100 * (SUM(incremental_margin) - SUM(cost_max)) / NULLIF(SUM(cost_max), 0), 0) AS roi_pct_worst,
    ROUND(100 * (SUM(incremental_margin) - SUM(cost_min)) / NULLIF(SUM(cost_min), 0), 0) AS roi_pct_best
FROM campaign_roi
GROUP BY campaign_type
ORDER BY roi_pct_worst DESC;

-- 4. Significance check by campaign type (Welch standard error, 95% confidence interval)
WITH changes AS (
    SELECT campaign_type, grp, during_daily - pre_daily AS change
    FROM did_panel_alt
),
stats AS (
    SELECT
        campaign_type,
        AVG(change)      FILTER (WHERE grp = 'treated') AS mean_t,
        AVG(change)      FILTER (WHERE grp = 'control') AS mean_c,
        VAR_SAMP(change) FILTER (WHERE grp = 'treated') AS var_t,
        VAR_SAMP(change) FILTER (WHERE grp = 'control') AS var_c,
        COUNT(*)         FILTER (WHERE grp = 'treated') AS n_t,
        COUNT(*)         FILTER (WHERE grp = 'control') AS n_c
    FROM changes
    GROUP BY campaign_type
),
did AS (
    SELECT
        campaign_type,
        mean_t - mean_c                     AS did,
        SQRT(var_t / n_t + var_c / n_c)     AS std_error
    FROM stats
)
SELECT
    campaign_type,
    ROUND(did, 2)                           AS did_per_household_day,
    ROUND(std_error, 2)                     AS std_error,
    ROUND(did - 1.96 * std_error, 2)        AS ci_low,
    ROUND(did + 1.96 * std_error, 2)        AS ci_high,
    CASE WHEN did - 1.96 * std_error > 0 OR did + 1.96 * std_error < 0
         THEN 'significant' ELSE 'not significant' END AS result
FROM did
ORDER BY campaign_type;

-- 5. Export ROI by campaign
COPY (SELECT * FROM campaign_roi)
TO 'data/processed/campaign_roi.csv' (HEADER, DELIMITER ',');
