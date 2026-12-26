"""Fonctions communes : connexions, référentiels, score de fraude et traitement d'un événement."""
import os
import datetime as dt
from statistics import mean
import psycopg2
from pymongo import MongoClient

PG_DSN = os.getenv("PG_DSN", "host=localhost port=5432 dbname=stripe user=stripe password=stripe")
MONGO_URI = os.getenv("MONGO_URI", "mongodb://localhost:27017")
ALERT_THRESHOLD = 0.8
MODEL = "rules_v1"

_mock_client = None


def pg_connect():
    return psycopg2.connect(PG_DSN)


def mongo_database():
    global _mock_client
    if MONGO_URI == "mock":                      # uniquement pour les tests automatiques
        import mongomock
        _mock_client = _mock_client or mongomock.MongoClient()
        client = _mock_client
    else:
        client = MongoClient(MONGO_URI)
    db = client["stripe_nosql"]
    db.fraud_alerts.create_index([("status", 1), ("score", -1), ("created_at", -1)])
    db.fraud_alerts.create_index("transaction_id", unique=True)
    return db


def load_reference(cur):
    ref = {}
    cur.execute("SELECT DISTINCT ON (currency_code) currency_code, rate_to_usd FROM exchange_rates ORDER BY currency_code, rate_date DESC")
    rates = dict(cur.fetchall())
    cur.execute("SELECT currency_code, minor_unit FROM currencies")
    ref["rates"] = {c: (float(rates[c]), m) for c, m in cur.fetchall()}
    cur.execute("SELECT country_code, geo_key FROM dwh.dim_geography")
    ref["geo"] = dict(cur.fetchall())
    cur.execute("SELECT currency_code, currency_key FROM dwh.dim_currency")
    ref["cur_key"] = dict(cur.fetchall())
    cur.execute("""SELECT pm.payment_method_id, d.pm_key FROM payment_methods pm
                   JOIN dwh.dim_payment_method d ON d.method_type = pm.method_type
                    AND d.brand IS NOT DISTINCT FROM pm.brand""")
    ref["pm_key"] = dict(cur.fetchall())
    cur.execute("SELECT customer_id, merchant_id, country_code FROM customers")
    ref["customers"] = {c: (m, k) for c, m, k in cur.fetchall()}
    return ref


def compute_score(prior, current, home_country):
    """Score de fraude (règles simples) à partir de l'historique récent du client."""
    ts = current["ts"]
    n1h = 1 + sum(1 for r in prior if 0 <= (ts - r["ts"]).total_seconds() <= 3600)
    score = min(0.45, 0.09 * max(0, n1h - 2))                                 # vélocité
    if prior and current["amount"] > 4 * mean(r["amount"] for r in prior):
        score += 0.25                                                          # montant inhabituel
    if current["country"] != home_country:
        score += 0.25                                                          # pays inhabituel
    if len({r["country"] for r in prior} | {current["country"]}) >= 3:
        score += 0.15                                                          # plusieurs pays
    return round(min(score, 1.0), 4), n1h


def process_event(ev, conn, db, ref):
    """Un événement de transaction : features (MongoDB), score (OLTP), faits (entrepôt), alerte."""
    ts = dt.datetime.fromisoformat(ev["created_at"])
    rate, minor = ref["rates"][ev["currency_code"]]
    amount_usd = round(ev["amount_minor"] / 10 ** minor * rate, 2)
    cust = ev["customer_id"]
    merchant, home = ref["customers"][cust]

    doc = db.ml_features.find_one({"_id": cust}) or {}
    prior = doc.get("recent", [])
    current = {"tx": ev["transaction_id"], "ts": ts, "amount": amount_usd, "country": ev["ip_country"]}
    score, n1h = compute_score(prior, current, home)
    recent = (prior + [current])[-50:]
    scores = (doc.get("fraud_scores", []) + [{"tx": ev["transaction_id"], "score": score, "model": MODEL}])[-20:]
    db.ml_features.replace_one({"_id": cust}, {
        "_id": cust, "version": "v1", "computed_at": ts, "tx_count_1h": n1h,
        "avg_amount_30d": round(mean(r["amount"] for r in recent), 2),
        "countries_7d": sorted({r["country"] for r in recent}),
        "recent": recent, "fraud_scores": scores}, upsert=True)

    with conn.cursor() as cur:
        cur.execute("UPDATE transactions SET fraud_score = %s WHERE transaction_id = %s", (score, ev["transaction_id"]))
        refunded = amount_usd if ev["status"] == "refunded" else 0
        cur.execute("""INSERT INTO dwh.fact_transactions
            (transaction_id, date_key, hour_of_day, merchant_key, customer_key, pm_key, geo_key, currency_key,
             device_type, status, amount_usd, refunded_usd, is_chargeback, fraud_score)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,FALSE,%s) ON CONFLICT (transaction_id) DO NOTHING""",
                    (ev["transaction_id"], int(ts.strftime("%Y%m%d")), ts.hour, merchant, cust,
                     ref["pm_key"][ev["payment_method_id"]], ref["geo"][ev["ip_country"]],
                     ref["cur_key"][ev["currency_code"]], ev["device_type"], ev["status"],
                     amount_usd, refunded, score))

    if score > ALERT_THRESHOLD:
        db.fraud_alerts.update_one({"transaction_id": ev["transaction_id"]}, {"$setOnInsert": {
            "transaction_id": ev["transaction_id"], "customer_id": cust, "score": score,
            "model_version": MODEL, "status": "open", "created_at": ts}}, upsert=True)
    return score, amount_usd
