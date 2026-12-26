-- =====================================================
-- Requêtes SQL métier (OLAP, schéma en étoile) + 1 requête OLTP
-- =====================================================

-- Q1. Chiffre d'affaires mensuel par région et croissance vs mois précédent
WITH m AS (
  SELECT g.region, d.year, d.month, SUM(f.amount_usd) AS revenue_usd
  FROM fact_transactions f
  JOIN dim_date d ON d.date_key = f.date_key
  JOIN dim_geography g ON g.geo_key = f.geo_key
  WHERE f.status = 'succeeded'
  GROUP BY g.region, d.year, d.month
)
SELECT region, year, month, revenue_usd,
       ROUND(100.0 * (revenue_usd - LAG(revenue_usd) OVER w) / NULLIF(LAG(revenue_usd) OVER w, 0), 1) AS growth_pct
FROM m
WINDOW w AS (PARTITION BY region ORDER BY year, month)
ORDER BY region, year, month;

-- Q2. Top 5 des marchands par chiffre d'affaires (depuis la vue pré-agrégée)
SELECT m.legal_name, SUM(a.revenue_usd) AS revenue_usd, SUM(a.nb_tx) AS nb_tx
FROM agg_daily_merchant a
JOIN dim_merchant m ON m.merchant_key = a.merchant_key
GROUP BY m.legal_name
ORDER BY revenue_usd DESC
LIMIT 5;

-- Q3. Fraude : part des transactions à risque (score > 0,8) par pays d'IP et appareil
SELECT g.country_name, f.device_type,
       COUNT(*) AS nb_tx,
       COUNT(*) FILTER (WHERE f.fraud_score > 0.8) AS nb_high_risk,
       ROUND(100.0 * COUNT(*) FILTER (WHERE f.fraud_score > 0.8) / COUNT(*), 2) AS high_risk_pct
FROM fact_transactions f
JOIN dim_geography g ON g.geo_key = f.geo_key
GROUP BY g.country_name, f.device_type
ORDER BY high_risk_pct DESC
LIMIT 10;

-- Q4. Segmentation clients (récence, fréquence, montant) en quartiles
WITH rfm AS (
  SELECT f.customer_key,
         MAX(d.full_date)  AS last_purchase,
         COUNT(*)          AS frequency,
         SUM(f.amount_usd) AS monetary
  FROM fact_transactions f
  JOIN dim_date d ON d.date_key = f.date_key
  WHERE f.status = 'succeeded'
  GROUP BY f.customer_key
), scored AS (
  SELECT *, NTILE(4) OVER (ORDER BY last_purchase) AS r,
            NTILE(4) OVER (ORDER BY frequency)     AS f,
            NTILE(4) OVER (ORDER BY monetary)      AS m
  FROM rfm
)
SELECT CASE WHEN r + f + m >= 10 THEN 'Champions'
            WHEN r + f + m >= 7  THEN 'Fidèles'
            ELSE 'À réactiver' END AS segment,
       COUNT(*) AS nb_clients, ROUND(AVG(monetary), 2) AS panier_total_moyen
FROM scored
GROUP BY 1
ORDER BY nb_clients DESC;

-- Q5. Série temporelle : CA quotidien et moyenne mobile sur 7 jours
SELECT d.full_date,
       SUM(a.revenue_usd) AS revenue_usd,
       ROUND(AVG(SUM(a.revenue_usd)) OVER (ORDER BY d.full_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 2) AS moyenne_mobile_7j
FROM agg_daily_merchant a
JOIN dim_date d ON d.date_key = a.date_key
GROUP BY d.full_date
ORDER BY d.full_date;

-- Q6. Taux de remboursement et de rétrofacturation par marchand
SELECT m.legal_name,
       ROUND(100.0 * SUM(a.refunded_usd) / NULLIF(SUM(a.revenue_usd), 0), 2) AS refund_rate_pct,
       SUM(a.nb_chargebacks) AS nb_chargebacks
FROM agg_daily_merchant a
JOIN dim_merchant m ON m.merchant_key = a.merchant_key
GROUP BY m.legal_name
ORDER BY refund_rate_pct DESC
LIMIT 5;

-- Q7. (OLTP) Détection de vélocité : clients avec 3 transactions ou plus en 10 minutes
SELECT customer_id, MIN(created_at) AS first_tx, COUNT(*) AS nb_tx
FROM (
  SELECT t.*, COUNT(*) OVER (PARTITION BY customer_id ORDER BY created_at
                             RANGE BETWEEN INTERVAL '10 minutes' PRECEDING AND CURRENT ROW) AS n10
  FROM transactions t
) x
WHERE n10 >= 3
GROUP BY customer_id;
