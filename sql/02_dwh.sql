CREATE SCHEMA dwh;
SET search_path = dwh;
-- =====================================================
-- Stripe - Modèle OLAP (schéma en étoile)
-- Testé sur PostgreSQL ; transposable tel quel sur Snowflake / Redshift
-- =====================================================
CREATE TABLE dim_date (
  date_key    INT PRIMARY KEY,            -- AAAAMMJJ
  full_date   DATE NOT NULL,
  year        SMALLINT, quarter SMALLINT, month SMALLINT,
  month_name  TEXT, week SMALLINT, day_of_week SMALLINT, is_weekend BOOLEAN
);
CREATE TABLE dim_merchant (                -- SCD de type 2 (historisation)
  merchant_key INT PRIMARY KEY,
  merchant_id  BIGINT NOT NULL,
  legal_name   TEXT, country_code CHAR(2), status TEXT,
  valid_from   DATE NOT NULL, valid_to DATE, is_current BOOLEAN NOT NULL
);
CREATE TABLE dim_customer (
  customer_key INT PRIMARY KEY,
  customer_id  BIGINT NOT NULL,
  country_code CHAR(2), segment TEXT, first_purchase_date DATE
);
CREATE TABLE dim_payment_method (
  pm_key INT PRIMARY KEY, method_type TEXT, brand TEXT
);
CREATE TABLE dim_geography (
  geo_key INT PRIMARY KEY, country_code CHAR(2), country_name TEXT, region TEXT
);
CREATE TABLE dim_currency (
  currency_key INT PRIMARY KEY, currency_code CHAR(3), currency_name TEXT
);
CREATE TABLE fact_transactions (
  transaction_id BIGINT PRIMARY KEY,
  date_key       INT NOT NULL REFERENCES dim_date,
  hour_of_day    SMALLINT,
  merchant_key   INT NOT NULL REFERENCES dim_merchant,
  customer_key   INT NOT NULL REFERENCES dim_customer,
  pm_key         INT NOT NULL REFERENCES dim_payment_method,
  geo_key        INT NOT NULL REFERENCES dim_geography,
  currency_key   INT NOT NULL REFERENCES dim_currency,
  device_type    TEXT,
  status         TEXT,
  amount_usd     NUMERIC(14,2) NOT NULL,
  refunded_usd   NUMERIC(14,2) NOT NULL DEFAULT 0,
  is_chargeback  BOOLEAN NOT NULL DEFAULT FALSE,
  fraud_score    NUMERIC(5,4)
);
CREATE INDEX idx_fact_date     ON fact_transactions (date_key);
CREATE INDEX idx_fact_merchant ON fact_transactions (merchant_key, date_key);
CREATE INDEX idx_fact_geo      ON fact_transactions (geo_key);

-- Pré-agrégation : vue matérialisée quotidienne par marchand
CREATE MATERIALIZED VIEW agg_daily_merchant AS
SELECT f.date_key, f.merchant_key,
       COUNT(*)                                        AS nb_tx,
       SUM(f.amount_usd) FILTER (WHERE f.status='succeeded') AS revenue_usd,
       SUM(f.refunded_usd)                             AS refunded_usd,
       COUNT(*) FILTER (WHERE f.fraud_score > 0.8)     AS nb_high_risk,
       COUNT(*) FILTER (WHERE f.is_chargeback)         AS nb_chargebacks
FROM fact_transactions f
GROUP BY f.date_key, f.merchant_key;
CREATE UNIQUE INDEX idx_agg_dm ON agg_daily_merchant (date_key, merchant_key);
