-- 1. RFM scores per household (1 = worst, 5 = best)
CREATE OR REPLACE TABLE rfm AS
WITH base AS (
    SELECT
        household_key,
        711 - last_day AS recency_days,
        n_baskets      AS frequency,
        total_sales    AS monetary
    FROM household_summary
),
scores AS (
    SELECT
        *,
        NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,  -- most recent buyers get 5
        NTILE(5) OVER (ORDER BY frequency ASC)     AS f_score,  -- most frequent get 5
        NTILE(5) OVER (ORDER BY monetary ASC)      AS m_score   -- biggest spenders get 5
    FROM base
)
SELECT * FROM scores;

-- Check: 2,500 households and 500 per score level
SELECT r_score, COUNT(*) AS households FROM rfm GROUP BY r_score ORDER BY r_score;

-- 2. Assign a segment from the RFM scores (rules are evaluated in order)
CREATE OR REPLACE TABLE rfm_segments AS
SELECT
    *,
    CASE
        WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
        WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'Loyal'
        WHEN r_score <= 2 AND f_score >= 3                  THEN 'At risk'
        WHEN r_score >= 4 AND f_score <= 2                  THEN 'New or promising'
        WHEN r_score <= 2 AND f_score <= 2                  THEN 'Hibernating'
        ELSE 'Needs attention'
    END AS segment
FROM rfm;

-- 3. Segment profile: size, value and campaign targeting
SELECT
    s.segment,
    COUNT(*)                                                     AS households,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)           AS pct_households,
    ROUND(100.0 * SUM(s.monetary) / SUM(SUM(s.monetary)) OVER (), 1) AS pct_sales,
    ROUND(MEDIAN(s.monetary), 0)                                 AS median_sales,
    ROUND(MEDIAN(s.recency_days), 0)                             AS median_recency_days,
    ROUND(100.0 * AVG(CASE WHEN c.household_key IS NOT NULL THEN 1 ELSE 0 END), 1) AS pct_targeted
FROM rfm_segments s
LEFT JOIN (SELECT DISTINCT household_key FROM campaign_households) c
       ON s.household_key = c.household_key
GROUP BY s.segment
ORDER BY pct_sales DESC;

-- 4. Export segments for the dashboard
COPY (SELECT household_key, recency_days, frequency, monetary, r_score, f_score, m_score, segment
      FROM rfm_segments)
TO 'data/processed/rfm_segments.csv' (HEADER, DELIMITER ',');