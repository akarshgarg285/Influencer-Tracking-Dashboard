-- Influencer campaign analysis (SQLite). Tables: influencers, posts, tracking_data, payouts
-- Run via analysis/influencer_sql_eda.ipynb, or: sqlite3 data/influencer.db < analysis/queries.sql

-- Q1. Campaign scorecard: orders, revenue, spend and ROAS (CTEs + joins)
-- payouts has no campaign key, so each creator's spend is allocated to campaigns by their revenue share
WITH inf_camp AS (
    SELECT Influencer_ID, Campaign, SUM(Orders) AS orders, SUM(Revenue) AS revenue
    FROM tracking_data GROUP BY Influencer_ID, Campaign
), inf_tot AS (
    SELECT ic.Influencer_ID, SUM(ic.revenue) AS revenue,
           (SELECT SUM(Total_Payout) FROM payouts p WHERE p.Influencer_ID = ic.Influencer_ID) AS spend
    FROM inf_camp ic GROUP BY ic.Influencer_ID
)
SELECT ic.Campaign, COUNT(*) AS creators, SUM(ic.orders) AS orders, ROUND(SUM(ic.revenue)) AS revenue,
       ROUND(SUM(it.spend * ic.revenue / it.revenue)) AS allocated_spend,
       ROUND(SUM(ic.revenue) / SUM(it.spend * ic.revenue / it.revenue), 2) AS roas
FROM inf_camp ic JOIN inf_tot it USING (Influencer_ID)
GROUP BY ic.Campaign
ORDER BY roas DESC;

-- Q2. Platform efficiency: revenue per unit of spend and engagement per reach
WITH inf AS (
    SELECT i.ID, i.Platform,
           (SELECT SUM(Revenue) FROM tracking_data t WHERE t.Influencer_ID = i.ID) AS revenue,
           (SELECT SUM(Total_Payout) FROM payouts p WHERE p.Influencer_ID = i.ID) AS spend
    FROM influencers i
), eng AS (
    SELECT Platform, 1.0 * SUM(Likes + Comments) / SUM(Reach) AS engagement_per_reach
    FROM posts GROUP BY Platform
)
SELECT inf.Platform, COUNT(*) AS creators, ROUND(SUM(revenue)) AS revenue, ROUND(SUM(spend)) AS spend,
       ROUND(SUM(revenue) / SUM(spend), 2) AS roas, ROUND(eng.engagement_per_reach * 100, 2) AS engagement_pct
FROM inf JOIN eng USING (Platform)
GROUP BY inf.Platform ORDER BY roas DESC;

-- Q3. Top 3 creators by ROAS within each platform (window function: RANK)
WITH perf AS (
    SELECT i.Name, i.Platform, i.Follower_Count,
           SUM(t.Revenue) / (SELECT SUM(Total_Payout) FROM payouts p WHERE p.Influencer_ID = i.ID) AS roas
    FROM influencers i JOIN tracking_data t ON t.Influencer_ID = i.ID
    GROUP BY i.ID
)
SELECT * FROM (
    SELECT *, RANK() OVER (PARTITION BY Platform ORDER BY roas DESC) AS rnk FROM perf
) WHERE rnk <= 3
ORDER BY Platform, rnk;

-- Q4. Weekly revenue per campaign: running total and week-over-week change (SUM OVER, LAG)
WITH weekly AS (
    SELECT Campaign, strftime('%Y-%W', Date) AS week, SUM(Revenue) AS revenue
    FROM tracking_data GROUP BY Campaign, week
)
SELECT Campaign, week, ROUND(revenue) AS revenue,
       ROUND(SUM(revenue) OVER (PARTITION BY Campaign ORDER BY week)) AS running_revenue,
       ROUND(100.0 * (revenue - LAG(revenue) OVER (PARTITION BY Campaign ORDER BY week))
             / LAG(revenue) OVER (PARTITION BY Campaign ORDER BY week), 1) AS wow_pct
FROM weekly ORDER BY Campaign, week;

-- Q5. Follower tier: does a bigger audience mean better returns? (CASE bucketing)
WITH tiered AS (
    SELECT i.ID,
           CASE WHEN Follower_Count < 10000 THEN '1 nano (<10k)'
                WHEN Follower_Count < 100000 THEN '2 micro (10k-100k)'
                WHEN Follower_Count < 500000 THEN '3 macro (100k-500k)'
                ELSE '4 mega (500k+)' END AS tier
    FROM influencers i
)
SELECT tier, COUNT(DISTINCT t.ID) AS creators,
       ROUND(100.0 * SUM(po.Likes + po.Comments) / SUM(po.Reach), 2) AS engagement_pct,
       ROUND((SELECT SUM(Revenue) FROM tracking_data tr JOIN tiered x ON x.ID = tr.Influencer_ID WHERE x.tier = t.tier)
           / (SELECT SUM(Total_Payout) FROM payouts pa JOIN tiered x ON x.ID = pa.Influencer_ID WHERE x.tier = t.tier), 2) AS roas
FROM tiered t JOIN posts po ON po.Influencer_ID = t.ID
GROUP BY tier ORDER BY tier;

-- Q6. Spend concentration: share of spend going to bottom-quartile ROAS creators (NTILE)
WITH perf AS (
    SELECT p.Influencer_ID, SUM(p.Total_Payout) AS spend,
           COALESCE((SELECT SUM(Revenue) FROM tracking_data t WHERE t.Influencer_ID = p.Influencer_ID), 0) AS revenue
    FROM payouts p GROUP BY p.Influencer_ID
), q AS (
    SELECT *, revenue / spend AS roas, NTILE(4) OVER (ORDER BY revenue / spend) AS roas_quartile FROM perf
)
SELECT roas_quartile, COUNT(*) AS creators, ROUND(MIN(roas), 2) AS min_roas, ROUND(MAX(roas), 2) AS max_roas,
       ROUND(100.0 * SUM(spend) / (SELECT SUM(spend) FROM perf), 1) AS pct_of_spend,
       ROUND(100.0 * SUM(revenue) / (SELECT SUM(revenue) FROM perf), 1) AS pct_of_revenue
FROM q GROUP BY roas_quartile ORDER BY roas_quartile;

-- Q7. Product mix: each product's share of its category's revenue (window over a partition)
SELECT i.Category, t.Product, ROUND(SUM(t.Revenue)) AS revenue,
       ROUND(100.0 * SUM(t.Revenue) / SUM(SUM(t.Revenue)) OVER (PARTITION BY i.Category), 1) AS pct_of_category
FROM tracking_data t JOIN influencers i ON i.ID = t.Influencer_ID
GROUP BY i.Category, t.Product ORDER BY i.Category, revenue DESC;
