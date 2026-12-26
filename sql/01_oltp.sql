-- =====================================================
-- Stripe - Modèle OLTP (PostgreSQL, 3NF)
-- Montants en unités mineures (centimes) : pas d'erreur d'arrondi
-- =====================================================
CREATE TABLE countries (
  country_code CHAR(2) PRIMARY KEY,
  country_name TEXT NOT NULL,
  region       TEXT NOT NULL
);
CREATE TABLE currencies (
  currency_code CHAR(3) PRIMARY KEY,
  currency_name TEXT NOT NULL,
  minor_unit    SMALLINT NOT NULL DEFAULT 2
);
CREATE TABLE exchange_rates (
  currency_code CHAR(3) REFERENCES currencies,
  rate_date     DATE NOT NULL,
  rate_to_usd   NUMERIC(18,8) NOT NULL,
  PRIMARY KEY (currency_code, rate_date)
);
CREATE TABLE merchants (
  merchant_id  BIGINT PRIMARY KEY,
  legal_name   TEXT NOT NULL,
  country_code CHAR(2) NOT NULL REFERENCES countries,
  status       TEXT NOT NULL CHECK (status IN ('active','suspended','closed')),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE products (
  product_id  BIGINT PRIMARY KEY,
  merchant_id BIGINT NOT NULL REFERENCES merchants,
  name        TEXT NOT NULL,
  category    TEXT
);
CREATE TABLE customers (
  customer_id  BIGINT PRIMARY KEY,
  merchant_id  BIGINT NOT NULL REFERENCES merchants,
  email_hash   CHAR(64) NOT NULL,          -- email haché (minimisation RGPD)
  country_code CHAR(2) REFERENCES countries,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at   TIMESTAMPTZ                 -- effacement logique puis purge
);
CREATE TABLE payment_methods (
  payment_method_id BIGINT PRIMARY KEY,
  customer_id       BIGINT NOT NULL REFERENCES customers,
  method_type       TEXT NOT NULL CHECK (method_type IN ('card','sepa','wallet','bank_transfer')),
  card_token        TEXT,                  -- jeton : jamais le numéro de carte (PCI-DSS)
  brand             TEXT,
  last4             CHAR(4)
);
CREATE TABLE transactions (
  transaction_id    BIGINT PRIMARY KEY,
  merchant_id       BIGINT NOT NULL REFERENCES merchants,
  customer_id       BIGINT NOT NULL REFERENCES customers,
  payment_method_id BIGINT NOT NULL REFERENCES payment_methods,
  amount_minor      BIGINT NOT NULL CHECK (amount_minor > 0),
  currency_code     CHAR(3) NOT NULL REFERENCES currencies,
  status            TEXT NOT NULL CHECK (status IN ('succeeded','failed','refunded')),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  ip_country        CHAR(2) REFERENCES countries,
  device_type       TEXT CHECK (device_type IN ('mobile','desktop','tablet','other')),
  fraud_score       NUMERIC(5,4) CHECK (fraud_score BETWEEN 0 AND 1)
);
-- Passage à l'échelle : partitionnement mensuel (clé primaire composite
-- transaction_id + created_at) ou sharding par merchant_id, voir le document.
CREATE TABLE refunds (
  refund_id      BIGINT PRIMARY KEY,
  transaction_id BIGINT NOT NULL REFERENCES transactions,
  amount_minor   BIGINT NOT NULL CHECK (amount_minor > 0),
  reason         TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE chargebacks (
  chargeback_id  BIGINT PRIMARY KEY,
  transaction_id BIGINT NOT NULL REFERENCES transactions,
  reason_code    TEXT NOT NULL,
  status         TEXT NOT NULL CHECK (status IN ('open','won','lost')),
  opened_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE subscriptions (
  subscription_id BIGINT PRIMARY KEY,
  merchant_id     BIGINT NOT NULL REFERENCES merchants,
  customer_id     BIGINT NOT NULL REFERENCES customers,
  product_id      BIGINT NOT NULL REFERENCES products,
  status          TEXT NOT NULL CHECK (status IN ('active','past_due','canceled')),
  started_at      TIMESTAMPTZ NOT NULL,
  canceled_at     TIMESTAMPTZ
);
-- Index
CREATE INDEX idx_tx_merchant_date ON transactions (merchant_id, created_at DESC);
CREATE INDEX idx_tx_customer      ON transactions (customer_id);
CREATE INDEX idx_tx_fraud         ON transactions (fraud_score) WHERE fraud_score > 0.8;
CREATE INDEX idx_refunds_tx       ON refunds (transaction_id);
CREATE INDEX idx_chargebacks_tx   ON chargebacks (transaction_id);
CREATE INDEX idx_sub_customer     ON subscriptions (customer_id);
