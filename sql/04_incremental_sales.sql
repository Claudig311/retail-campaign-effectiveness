-- 1. Panel: one row per campaign x household (treated or control),
--    with daily spend before and during the campaign
CREATE OR REPLACE TABLE did_panel AS
WITH camp AS (
    -- Campaign windows: the "before" window has the same length as the campaign
    SELECT
        campaign,
        description AS campaign_type,
        start_day,
        end_day,
        end_day - start_day + 1                               AS dur,
        GREATEST(1, start_day - (end_day - start_day + 1))     AS pre_start,
        start_day - 1                                          AS pre_end,
        start_day - GREATEST(1, start_day - (end_day - start_day + 1)) AS pre_days
    FROM campaigns
),
never_targeted AS (
    -- Control group: households that never received any campaign
    SELECT household_key
    FROM household_summary
    WHERE household_key NOT IN (SELECT household_key FROM campaign_households)
),
panel AS (
    -- Treated households of each campaign + the whole control group for every campaign
    SELECT DISTINCT campaign, household_key, 'treated' AS grp FROM campaign_households
    UNION ALL
    SELECT c.campaign, n.household_key, 'control' AS grp
    FROM camp c CROSS JOIN never_targeted n
)
SELECT
    p.campaign,
    c.campaign_type,
    p.household_key,
    p.grp,
    c.dur,
    COALESCE(SUM(t.sales_value) FILTER (WHERE t.day BETWEEN c.pre_start AND c.pre_end), 0) / c.pre_days AS pre_daily,
    COALESCE(SUM(t.sales_value) FILTER (WHERE t.day BETWEEN c.start_day AND c.end_day), 0) / c.dur    AS during_daily
FROM panel p
JOIN camp c ON p.campaign = c.campaign
LEFT JOIN transactions t
       ON t.household_key = p.household_key
      AND t.day BETWEEN c.pre_start AND c.end_day
GROUP BY p.campaign, c.campaign_type, p.household_key, p.grp, c.dur, c.pre_days;

-- Check: 7,208 treated rows + 30 campaigns x 916 control households = 34,688 rows
SELECT grp, COUNT(*) AS n_rows FROM did_panel GROUP BY grp;

-- 2. Difference-in-differences by campaign
CREATE OR REPLACE TABLE did_by_campaign AS
SELECT
    campaign,
    campaign_type,
    dur,
    COUNT(*)          FILTER (WHERE grp = 'treated') AS n_treated,
    AVG(pre_daily)    FILTER (WHERE grp = 'treated') AS treated_pre,
    AVG(during_daily) FILTER (WHERE grp = 'treated') AS treated_during,
    AVG(pre_daily)    FILTER (WHERE grp = 'control') AS control_pre,
    AVG(during_daily) FILTER (WHERE grp = 'control') AS control_during
FROM did_panel
GROUP BY campaign, campaign_type, dur;

SELECT
    campaign,
    campaign_type,
    n_treated,
    ROUND(treated_pre, 2)                    AS treated_pre,
    ROUND(treated_during, 2)                 AS treated_during,
    ROUND(control_pre, 2)                    AS control_pre,
    ROUND(control_during, 2)                 AS control_during,
    ROUND((treated_during - treated_pre) - (control_during - control_pre), 2) AS did_per_household_day,
    ROUND(((treated_during - treated_pre) - (control_during - control_pre)) * dur * n_treated, 0) AS incremental_sales
FROM did_by_campaign
ORDER BY incremental_sales DESC;

-- 3. Difference-in-differences by campaign type
SELECT
    campaign_type,
    COUNT(*) FILTER (WHERE grp = 'treated')                    AS assignments,
    ROUND(AVG(pre_daily)    FILTER (WHERE grp = 'treated'), 2) AS treated_pre,
    ROUND(AVG(during_daily) FILTER (WHERE grp = 'treated'), 2) AS treated_during,
    ROUND(AVG(pre_daily)    FILTER (WHERE grp = 'control'), 2) AS control_pre,
    ROUND(AVG(during_daily) FILTER (WHERE grp = 'control'), 2) AS control_during,
    ROUND(  (AVG(during_daily) FILTER (WHERE grp = 'treated') - AVG(pre_daily) FILTER (WHERE grp = 'treated'))
          - (AVG(during_daily) FILTER (WHERE grp = 'control') - AVG(pre_daily) FILTER (WHERE grp = 'control')), 2) AS did_per_household_day,
    ROUND(100 * ( (AVG(during_daily) FILTER (WHERE grp = 'treated') - AVG(pre_daily) FILTER (WHERE grp = 'treated'))
                - (AVG(during_daily) FILTER (WHERE grp = 'control') - AVG(pre_daily) FILTER (WHERE grp = 'control')))
              / AVG(pre_daily) FILTER (WHERE grp = 'treated'), 1)  AS uplift_pct
FROM did_panel
GROUP BY campaign_type
ORDER BY uplift_pct DESC;

-- Total incremental sales by type (sum of the campaign-level estimates)
SELECT
    campaign_type,
    ROUND(SUM(((treated_during - treated_pre) - (control_during - control_pre)) * dur * n_treated), 0) AS incremental_sales
FROM did_by_campaign
GROUP BY campaign_type
ORDER BY incremental_sales DESC;

-- 4. Difference-in-differences by campaign type and RFM segment
SELECT
    d.campaign_type,
    s.segment,
    COUNT(*)                      FILTER (WHERE d.grp = 'treated') AS assignments,
    COUNT(DISTINCT d.household_key) FILTER (WHERE d.grp = 'control') AS control_households,
    ROUND(  (AVG(d.during_daily) FILTER (WHERE d.grp = 'treated') - AVG(d.pre_daily) FILTER (WHERE d.grp = 'treated'))
          - (AVG(d.during_daily) FILTER (WHERE d.grp = 'control') - AVG(d.pre_daily) FILTER (WHERE d.grp = 'control')), 2) AS did_per_household_day
FROM did_panel d
JOIN rfm_segments s ON d.household_key = s.household_key
GROUP BY d.campaign_type, s.segment
ORDER BY d.campaign_type, did_per_household_day DESC;

-- 5. Export campaign-level results
COPY (
    SELECT campaign, campaign_type, dur, n_treated,
           treated_pre, treated_during, control_pre, control_during,
           (treated_during - treated_pre) - (control_during - control_pre) AS did_per_household_day,
           ((treated_during - treated_pre) - (control_during - control_pre)) * dur * n_treated AS incremental_sales
    FROM did_by_campaign
) TO 'data/processed/did_by_campaign.csv' (HEADER, DELIMITER ',');

-- 6. Robustness check: alternative control group
--    Control = households targeted at some point, but by no campaign that overlaps
--    this campaign's pre or during window
CREATE OR REPLACE TABLE did_panel_alt AS
WITH camp AS (
    SELECT campaign, description AS campaign_type, start_day, end_day,
           end_day - start_day + 1                                        AS dur,
           GREATEST(1, start_day - (end_day - start_day + 1))             AS pre_start,
           start_day - 1                                                  AS pre_end,
           start_day - GREATEST(1, start_day - (end_day - start_day + 1)) AS pre_days
    FROM campaigns
),
exposed AS (
    -- Households exposed to any campaign overlapping the window of campaign c
    SELECT DISTINCT c.campaign, ch.household_key
    FROM camp c
    CROSS JOIN campaign_households ch
    JOIN campaigns c2 ON ch.campaign = c2.campaign
    WHERE c2.start_day <= c.end_day AND c2.end_day >= c.pre_start
),
ever_targeted AS (
    SELECT DISTINCT household_key FROM campaign_households
),
panel AS (
    SELECT DISTINCT campaign, household_key, 'treated' AS grp FROM campaign_households
    UNION ALL
    SELECT c.campaign, e.household_key, 'control' AS grp
    FROM camp c CROSS JOIN ever_targeted e
    WHERE NOT EXISTS (SELECT 1 FROM exposed x
                      WHERE x.campaign = c.campaign AND x.household_key = e.household_key)
)
SELECT p.campaign, c.campaign_type, p.household_key, p.grp, c.dur,
    COALESCE(SUM(t.sales_value) FILTER (WHERE t.day BETWEEN c.pre_start AND c.pre_end), 0) / c.pre_days AS pre_daily,
    COALESCE(SUM(t.sales_value) FILTER (WHERE t.day BETWEEN c.start_day AND c.end_day), 0) / c.dur    AS during_daily
FROM panel p
JOIN camp c ON p.campaign = c.campaign
LEFT JOIN transactions t
       ON t.household_key = p.household_key
      AND t.day BETWEEN c.pre_start AND c.end_day
GROUP BY p.campaign, c.campaign_type, p.household_key, p.grp, c.dur, c.pre_days;

-- 6a. Size of the alternative control group per campaign
SELECT campaign, campaign_type,
       COUNT(*) FILTER (WHERE grp = 'treated') AS n_treated,
       COUNT(*) FILTER (WHERE grp = 'control') AS n_control
FROM did_panel_alt
GROUP BY campaign, campaign_type
ORDER BY n_control;

-- 6b. DiD by campaign type with the alternative control
SELECT
    campaign_type,
    ROUND(AVG(pre_daily)    FILTER (WHERE grp = 'treated'), 2) AS treated_pre,
    ROUND(AVG(during_daily) FILTER (WHERE grp = 'treated'), 2) AS treated_during,
    ROUND(AVG(pre_daily)    FILTER (WHERE grp = 'control'), 2) AS control_pre,
    ROUND(AVG(during_daily) FILTER (WHERE grp = 'control'), 2) AS control_during,
    ROUND(  (AVG(during_daily) FILTER (WHERE grp = 'treated') - AVG(pre_daily) FILTER (WHERE grp = 'treated'))
          - (AVG(during_daily) FILTER (WHERE grp = 'control') - AVG(pre_daily) FILTER (WHERE grp = 'control')), 2) AS did_per_household_day
FROM did_panel_alt
GROUP BY campaign_type
ORDER BY did_per_household_day DESC;