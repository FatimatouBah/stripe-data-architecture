-- Données de référence et dimensions (démonstration)
SET search_path = public;
INSERT INTO countries VALUES ('FR','France','EU'),('DE','Allemagne','EU'),('US','États-Unis','NA'),('GB','Royaume-Uni','EU'),('BR','Brésil','LATAM'),('JP','Japon','APAC');
INSERT INTO currencies VALUES ('EUR','Euro',2),('USD','Dollar US',2),('GBP','Livre sterling',2),('BRL','Réal',2),('JPY','Yen',0);
INSERT INTO exchange_rates VALUES ('EUR',current_date,1.08),('USD',current_date,1.0),('GBP',current_date,1.27),('BRL',current_date,0.19),('JPY',current_date,0.0067);
INSERT INTO merchants SELECT g, 'Marchand '||g, (ARRAY['FR','DE','US','GB','BR','JP'])[1+g%6], 'active', now() FROM generate_series(1,20) g;
INSERT INTO customers SELECT g, 1+(g%20), encode(sha256(('client'||g)::bytea),'hex'), (ARRAY['FR','DE','US','GB','BR','JP'])[1+g%6], now(), NULL FROM generate_series(1,500) g;
INSERT INTO payment_methods
SELECT g, g, (ARRAY['card','card','sepa','wallet'])[1+g%4], 'tok_'||g,
       (ARRAY['visa','mastercard',NULL,'apple_pay'])[1+g%4],
       CASE WHEN g%4 IN (0,1) THEN lpad((g%10000)::text,4,'0') END
FROM generate_series(1,500) g;

SET search_path = dwh;
INSERT INTO dim_geography VALUES (1,'FR','France','EU'),(2,'DE','Allemagne','EU'),(3,'US','États-Unis','NA'),(4,'GB','Royaume-Uni','EU'),(5,'BR','Brésil','LATAM'),(6,'JP','Japon','APAC');
INSERT INTO dim_currency VALUES (1,'EUR','Euro'),(2,'USD','Dollar US'),(3,'GBP','Livre sterling'),(4,'BRL','Réal'),(5,'JPY','Yen');
INSERT INTO dim_payment_method VALUES (1,'card','visa'),(2,'card','mastercard'),(3,'sepa',NULL),(4,'wallet','apple_pay');
INSERT INTO dim_date
SELECT to_char(d,'YYYYMMDD')::int, d, EXTRACT(year FROM d), EXTRACT(quarter FROM d), EXTRACT(month FROM d),
       to_char(d,'TMMonth'), EXTRACT(week FROM d), EXTRACT(isodow FROM d), EXTRACT(isodow FROM d) >= 6
FROM generate_series('2026-01-01'::date,'2030-12-31','1 day') d;
INSERT INTO dim_merchant SELECT merchant_id, merchant_id, legal_name, country_code, status, '2026-01-01', NULL, TRUE FROM public.merchants;
INSERT INTO dim_customer SELECT customer_id, customer_id, country_code, (ARRAY['premium','standard','occasionnel'])[1+customer_id%3], current_date FROM public.customers;
