"""Rapport de démonstration : état du pipeline, réconciliation et résultats métier."""
from common import pg_connect, mongo_database

conn = pg_connect(); cur = conn.cursor(); db = mongo_database()


def q(sql):
    cur.execute(sql)
    return cur.fetchall()


print("=" * 62)
print("ÉTAT DU PIPELINE")
oltp = q("SELECT COUNT(*) FROM transactions")[0][0]
dwh = q("SELECT COUNT(*) FROM dwh.fact_transactions")[0][0]
pending = q("SELECT COUNT(*) FROM outbox_events WHERE processed_at IS NULL")[0][0]
print(f"  OLTP (PostgreSQL)      : {oltp} transactions")
print(f"  OLAP (entrepôt)        : {dwh} faits")
print(f"  Événements en attente  : {pending}")
print(f"  NoSQL (MongoDB)        : {db.ml_features.count_documents({})} fiches de features, "
      f"{db.fraud_alerts.count_documents({})} alertes, {db.rejected_events.count_documents({})} rejets")
print("=" * 62)
print("RÉCONCILIATION OLTP / OLAP")
print("  Écart de nombre de lignes :", oltp - dwh, "-> OK" if oltp == dwh else "-> ÉCART À ANALYSER")
sc = q("SELECT COUNT(*) FROM transactions WHERE fraud_score IS NULL")[0][0]
print("  Transactions sans score    :", sc, "-> OK" if sc == 0 else "-> en cours de traitement")
print("=" * 62)
print("CA PAR RÉGION (SQL, schéma en étoile)")
for r in q("""SELECT g.region, COUNT(*), ROUND(SUM(f.amount_usd) FILTER (WHERE f.status='succeeded'),2)
              FROM dwh.fact_transactions f JOIN dwh.dim_geography g USING (geo_key) GROUP BY 1 ORDER BY 3 DESC"""):
    print(f"  {r[0]:<6} {r[1]:>5} transactions   {r[2]:>12} USD")
print("=" * 62)
print("ALERTES DE FRAUDE (MongoDB, score > 0,8)")
alerts = list(db.fraud_alerts.find({"status": "open"}).sort("score", -1).limit(10))
for a in alerts:
    print(f"  transaction {a['transaction_id']:>6}  client {a['customer_id']:>4}  score {a['score']:.2f}  {a['created_at']:%H:%M:%S}")
if not alerts:
    print("  aucune alerte")
if alerts:
    c = alerts[0]["customer_id"]
    f = db.ml_features.find_one({"_id": c}, {"recent": 0})
    print(f"\n  Fiche de features du client {c} : {f['tx_count_1h']} paiements/h, pays {f['countries_7d']}, panier moyen {f['avg_amount_30d']} USD")
print("=" * 62)
print("SCORES ENREGISTRÉS DANS L'OLTP (transactions à risque)")
for r in q("SELECT transaction_id, customer_id, ip_country, fraud_score FROM transactions WHERE fraud_score > 0.8 ORDER BY fraud_score DESC, transaction_id LIMIT 5"):
    print(f"  transaction {r[0]:>6}  client {r[1]:>4}  pays {r[2]}  score {r[3]}")
