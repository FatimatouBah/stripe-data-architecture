-- Simulation du CDC : chaque nouvelle transaction crée un événement dans la table outbox.
-- En production, Debezium lit le journal WAL de PostgreSQL et publie dans Kafka (voir document).
SET search_path = public;
CREATE TABLE outbox_events (
  event_id     BIGSERIAL PRIMARY KEY,
  payload      JSONB NOT NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  processed_at TIMESTAMPTZ
);
CREATE INDEX idx_outbox_pending ON outbox_events (event_id) WHERE processed_at IS NULL;
CREATE OR REPLACE FUNCTION tx_to_outbox() RETURNS trigger AS $$
BEGIN
  INSERT INTO outbox_events (payload) VALUES (jsonb_build_object(
    'transaction_id', NEW.transaction_id, 'merchant_id', NEW.merchant_id, 'customer_id', NEW.customer_id,
    'payment_method_id', NEW.payment_method_id, 'amount_minor', NEW.amount_minor,
    'currency_code', NEW.currency_code, 'status', NEW.status,
    'created_at', to_char(NEW.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US'),
    'ip_country', NEW.ip_country, 'device_type', NEW.device_type));
  RETURN NEW;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_tx_outbox AFTER INSERT ON transactions FOR EACH ROW EXECUTE FUNCTION tx_to_outbox();
