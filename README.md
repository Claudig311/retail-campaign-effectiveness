# retail-campaign-effectiveness
Retail campaign effectiveness: incremental sales and ROI by campaign type and customer segment, with SQL and Tableau

# Data notes

Source: dunnhumby, *The Complete Journey* ([Kaggle](https://www.kaggle.com/datasets/frtgnn/dunnhumby-the-complete-journey)).
About two years (days 1–711) of grocery purchases by 2,500 households of a US retailer, with marketing campaigns and coupons. Amounts are in US dollars.

## How to get the data

Raw files are not stored in this repository (`transaction_data.csv` exceeds GitHub's 100 MB limit).

1. Download the dataset from Kaggle (free account required).
2. Unzip the CSV files into `data/raw/`. `causal_data.csv` is not used and can be deleted.
3. Run `sql/00_load_data.sql` in DuckDB.

## Tables

| Table (DuckDB name) | Source file | Rows | Grain (one row per…) | Key columns |
| --- | --- | --- | --- | --- |
| `transactions` | transaction_data.csv | 2,595,732 | product line in a basket | household_key, basket_id, product_id, day |
| `households` | hh_demographic.csv | 801 | household with demographics | household_key |
| `products` | product.csv | 92,353 | product | product_id |
| `campaigns` | campaign_desc.csv | 30 | campaign | campaign |
| `campaign_households` | campaign_table.csv | 7,208 | household × campaign received | household_key, campaign |
| `coupons` | coupon.csv | 124,548 | coupon × product it applies to | coupon_upc, product_id, campaign |
| `coupon_redemptions` | coupon_redempt.csv | 2,318 | coupon redeemed by a household | household_key, coupon_upc, campaign, day |

## Main columns of `transactions`

| Column | Meaning |
| --- | --- |
| `sales_value` | Amount received by the retailer, after loyalty and coupon-match discounts |
| `retail_disc` | Loyalty card discount (stored as negative) |
| `coupon_disc` | Manufacturer coupon discount (stored as negative) |
| `coupon_match_disc` | Retailer's match of a manufacturer coupon (stored as negative) |
| `day`, `week_no` | Day (1–711) and week (1–102) of the purchase; no calendar dates |

## Data quality checks

Queries in `sql/00_data_quality.sql`.

| Check | Result | Action |
| --- | --- | --- |
| Missing values in key columns | 0 | None needed |
| Zero or negative sales | 0 negative; 18,850 zero-value lines (0.7%); 14,466 zero-quantity lines (0.6%); 36 positive discounts | Keep in sales totals; exclude zero-quantity lines from product and basket counts |
| Duplicate rows | 0 | None needed |
| Transactions without product | 0 | None needed |
| Campaign households without purchases | 0 | None needed |
| Redemptions outside campaign window | 0 of 2,318 | None needed |
| Campaigns per household | 1 to 17; only 268 of 1,584 targeted households (17%) received a single campaign | Campaign effects overlap: measure by campaign type and against never-targeted households |
| Coverage | 2,500 households; 801 (32%) with demographics; 1,584 (63%) with at least one campaign; 916 (37%) never targeted | Demographic analysis covers a third of customers; never-targeted households form the control group |

## Notes

- Column names are uppercase in the files except `household_key`; DuckDB is case-insensitive.

## Customer overview

- **Typical household:** median spend of $2,158 over two years (mean $3,223), about one shopping trip a week, median basket of $27.4.
- **Concentrated sales:** the top 20% of households generate 53% of sales; the bottom 20%, only 2.5%.
- **Grocery dominates:** 51% of sales, followed by drugstore and general merchandise (13%).
- **Campaigns target the best customers:** targeted households spend 4.4× more than never-targeted ones ($4,492 vs $1,029), mainly because they shop four times as often. This is selection bias, not campaign impact: a fair measure needs a before/after comparison against a control group.
- **Income:** spend rises with income, but high-income bands have very few households and demographics cover only 32% of customers.

## RFM segmentation

| Segment | Households | % of sales | Median spend | % targeted by campaigns |
| --- | --- | --- | --- | --- |
| Champions | 511 (20%) | 45.7% | $5,887 | 98% |
| Loyal | 527 (21%) | 25.6% | $2,911 | 92% |
| At risk | 349 (14%) | 14.3% | $2,739 | 87% |
| Hibernating | 651 (26%) | 7.2% | $665 | 20% |
| Needs attention | 277 (11%) | 4.4% | $1,174 | 44% |
| New or promising | 185 (7%) | 2.7% | $998 | 25% |

- **Champions and Loyal households (41%) generate 71% of sales.**
- **At-risk households are valuable:** their typical spend matches Loyal customers, but they have not shopped for a median of 18 days.
- **Campaigns go almost exclusively to the best customers** (98% of Champions) and rarely to new customers (25%). The key question is whether discounts to Champions are incremental or subsidise purchases they would make anyway.
- Recency is measured against the last day of the data (day 711), so "at risk" is relative to a short window.

## Campaign reach and redemption

| Campaign type | Campaigns | Avg households per campaign | Redemption rate |
| --- | --- | --- | --- |
| Type A | 5 | ~800 | 16.0% |
| Type B | 19 | ~140 | 7.9% |
| Type C | 6 | ~100 | 7.7% |

- **Personalised campaigns (Type A) redeem at twice the rate of the others.** Each Type A customer receives 16 coupons selected from their purchase history.
- **Three Type A campaigns (8, 13, 18) account for 71% of all redemptions.**
- **Small campaigns are unreliable on their own:** several have 12–17 targeted households, so one redemption moves the rate by 6–8 points. Results are compared by campaign type.
- **Redemption follows loyalty:** 44% of targeted Champions redeem at least one coupon, versus 9% of Hibernating households. A redemption is not proof of extra spending; incremental sales are measured next.

### Incremental sales (difference-in-differences)
- Method: for each campaign, daily spend per household in a pre-window of equal length vs. during the campaign; treated households vs. a control group. DiD = (treated change) − (control change).
- Control 1 (never-targeted households, n = 916): total net incremental sales ≈ −$37.5k across 30 campaigns (TypeA +$2.2k, TypeB −$35.5k, TypeC −$4.2k), ~0.5% of total sales. Campaigns of the same type showed opposite signs (e.g. campaign 18: +$19.8k; campaign 13: −$16.6k), suggesting noise rather than effect.
- Control 1 is not comparable: never-targeted households spend ~6x less ($1–2/day vs. $8–14/day) and 57% are Hibernating. Treated households' pre-windows also overlap other campaigns.
- Robustness check (Control 2: households targeted at some point but by no campaign overlapping the window): spend $5–6/day, much closer to the treated group. DiD remains negative for all types: TypeA −$0.15 (−1.9%), TypeB −$0.32 (−2.8%), TypeC −$0.39 (−3.3%) per household per day.
- Control 2 size: 62–221+ households per campaign (minimum 62, campaign 15), above the 30-household threshold for all 30 campaigns. Campaign 15 has only 17 treated households and is not reliable.
- Segment-level DiD is negative for all segments with adequate samples; Champions (10 control households) are not reliable.
- **Conclusion: no evidence that campaigns generate incremental sales.** Coupons are mostly redeemed by Champions and Loyal customers, who would have bought anyway, so campaigns largely subsidise existing demand. TypeA (personalised) performs least badly.
- Limitations: non-random assignment, overlapping campaigns, no confidence intervals.

### Coupon cost, ROI and significance
**Coupon cost**
- Campaign coupon cost was estimated by matching each redemption (`coupon_redemptions`) to the purchase line it discounted (same household, same day, product covered by the coupon, coupon discount < 0).
- Only ~3% of all coupon discounts ($1.6k of $50.2k) can be attributed to the 30 campaigns; the rest are mainly manufacturer coupons unrelated to the retailer's campaigns.
- 1,388 purchase lines were matched for 2,318 redemptions (~60%): some redemptions are recorded on a different day or on a product variant not listed in `coupons`. The attributed cost is therefore a lower bound.
- Since it is unclear who funds each discount, cost is reported as a range: minimum = retailer match only ($206), maximum = full coupon discount ($1,549).
- The data excludes printing, mailing and advertising costs, so true campaign costs are higher.

**Why ROI % is not reported**
- The known cost is tiny and incomplete, so ROI % is dominated by an unreliable denominator (e.g. TypeB ranges from −2,347% to −21,556%).
- Results are reported as incremental sales in dollars, which depend only on sales data that is complete.

| Campaign type | Incremental sales | Incremental margin (25%) |
|---|---|---|
| TypeA | −$26,595 | −$6,649 |
| TypeB | −$32,656 | −$8,164 |
| TypeC | −$5,839 | −$1,460 |

- Results are robust to the gross-margin assumption: a higher margin scales the loss but cannot change its sign.

**Campaign-level vs. type-level conclusions**
- Campaign-level estimates are unstable (e.g. campaign 13 flips from −$16.6k to +$10.8k depending on the control group), so conclusions are drawn at campaign-type level, where both control groups agree.

**Significance (95% confidence interval, alternative control group)**
| Campaign type | DiD per household/day | 95% CI | Result |
|---|---|---|---|
| TypeA | −$0.15 | [−0.33; 0.03] | Not significant |
| TypeB | −$0.32 | [−0.54; −0.10] | Significant |
| TypeC | −$0.39 | [−0.86; 0.08] | Not significant |

- **TypeA:** no evidence of an effect; even in the best case it would add only $0.03 per household per day.
- **TypeB:** campaigns reduce spend by $0.10–$0.54 per household per day. With negative incremental sales, any additional cost only worsens the result, so they are not profitable.
- **TypeC:** inconclusive due to the small sample (574 assignments vs. 2,655 for TypeB), although the estimate is the most negative of the three.
- Caveat: the same household appears in several campaigns of the same type, so observations are not fully independent and the intervals are somewhat too narrow.