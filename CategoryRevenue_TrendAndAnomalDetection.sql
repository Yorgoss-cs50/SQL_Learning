USE master ;   
GO

DECLARE @start DATE = (SELECT DATEFROMPARTS(YEAR(MIN(order_date)), MONTH(MIN(order_date)), 1) FROM gold.fact_sales);
DECLARE @end   DATE = (SELECT DATEFROMPARTS(YEAR(MAX(order_date)), MONTH(MAX(order_date)), 1) FROM gold.fact_sales);

WITH months AS (                         -- 1. Recursive calendar: one row per month, no gaps
    SELECT @start AS month_start
    UNION ALL
    SELECT DATEADD(MONTH, 1, month_start) FROM months WHERE month_start < @end
),
sales AS (                               -- 2. Monthly revenue, orders, customers per category
    SELECT p.category,
           DATEFROMPARTS(YEAR(f.order_date), MONTH(f.order_date), 1) AS month_start,
           CAST(SUM(f.sales_amount) AS DECIMAL(18,2)) AS revenue,
           COUNT(DISTINCT f.order_number) AS orders,
           COUNT(DISTINCT f.customer_key) AS customers
    FROM gold.fact_sales f
    JOIN gold.dim_products p ON p.product_key = f.product_key
    WHERE f.order_date IS NOT NULL AND p.category IS NOT NULL
    GROUP BY p.category, DATEFROMPARTS(YEAR(f.order_date), MONTH(f.order_date), 1)
),
first_sale AS (                          -- 3. When each category started selling
    SELECT category, MIN(month_start) AS first_month FROM sales GROUP BY category
),
filled AS (                              -- 4. Spine of category x month, missing months become 0
    SELECT fs.category, m.month_start,
           ISNULL(s.revenue, 0) AS revenue, ISNULL(s.orders, 0) AS orders, ISNULL(s.customers, 0) AS customers
    FROM first_sale fs
    JOIN months m ON m.month_start >= fs.first_month
    LEFT JOIN sales s ON s.category = fs.category AND s.month_start = m.month_start
),
stats AS (                               -- 5. Window functions: lags, moving averages, rolling stdev
    SELECT *,
           LAG(revenue, 1)  OVER (PARTITION BY category ORDER BY month_start) AS prev_revenue,
           LAG(revenue, 12) OVER (PARTITION BY category ORDER BY month_start) AS revenue_last_year,
           AVG(revenue)   OVER (PARTITION BY category ORDER BY month_start ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS ma_3m,
           AVG(revenue)   OVER (PARTITION BY category ORDER BY month_start ROWS BETWEEN 6 PRECEDING AND 1 PRECEDING) AS roll_avg_6m,
           STDEV(revenue) OVER (PARTITION BY category ORDER BY month_start ROWS BETWEEN 6 PRECEDING AND 1 PRECEDING) AS roll_sd_6m,
           COUNT(*)       OVER (PARTITION BY category ORDER BY month_start ROWS BETWEEN 6 PRECEDING AND 1 PRECEDING) AS roll_obs
    FROM filled
),
scored AS (                              -- 6. Z-score, MoM %, YoY %
    SELECT *,
           CAST((revenue - roll_avg_6m) / NULLIF(roll_sd_6m, 0) AS DECIMAL(8,2)) AS z_score,
           CAST(100.0 * (revenue - prev_revenue) / NULLIF(prev_revenue, 0) AS DECIMAL(9,1)) AS mom_pct,
           CAST(100.0 * (revenue - revenue_last_year) / NULLIF(revenue_last_year, 0) AS DECIMAL(9,1)) AS yoy_pct
    FROM stats
),
flagged AS (                             -- 7. Business rules: anomaly type and severity
    SELECT *,
           CASE WHEN roll_obs < 4 OR z_score IS NULL THEN 'Insufficient history'
                WHEN z_score >=  2 THEN 'Spike'
                WHEN z_score <= -2 THEN 'Drop'
                ELSE 'Normal' END AS anomaly_type,
           CASE WHEN roll_obs < 4 OR z_score IS NULL THEN NULL
                WHEN ABS(z_score) >= 3 THEN 'Severe'
                WHEN ABS(z_score) >= 2 THEN 'Moderate'
                ELSE 'None' END AS severity
    FROM scored
)
SELECT category, month_start, revenue, orders, customers,
       CAST(ma_3m AS DECIMAL(18,2)) AS moving_avg_3m,
       CAST(roll_avg_6m AS DECIMAL(18,2)) AS trailing_avg_6m,
       z_score, mom_pct, yoy_pct, anomaly_type, severity,
       CAST(100.0 * revenue / NULLIF(SUM(revenue) OVER (PARTITION BY month_start), 0) AS DECIMAL(5,1)) AS share_of_month_pct,
       DENSE_RANK() OVER (PARTITION BY category ORDER BY ABS(z_score) DESC) AS anomaly_rank_in_category
FROM flagged
-- WHERE anomaly_type IN ('Spike', 'Drop')   -- uncomment to see only the exceptions
ORDER BY category, month_start
OPTION (MAXRECURSION 0);