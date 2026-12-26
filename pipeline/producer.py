"""Simule l'API Stripe : écrit des paiements dans PostgreSQL, dont une rafale de fraude."""
import argparse, random, time
import datetime as dt
from common import pg_connect

CUR = {"FR": "EUR", "DE": "EUR", "US": "USD", "GB": "GBP", "BR": "BRL", "JP": "JPY"}
BASE = {"EUR": 40, "USD": 45, "GBP": 35, "BRL": 220, "JPY": 6000}   # montant moyen en unités de devise
COUNTRIES = list(CUR)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=200, help="nombre de paiements normaux")
    ap.add_argument("--fraud", action="store_true", help="ajoute une rafale de fraude")
    ap.add_argument("--delay", type=float, default=0.0, help="pause entre deux paiements (secondes)")
    ap.add_argument("--seed", type=int, default=None)
    a = ap.parse_args()
    random.seed(a.seed)
    conn = pg_connect(); cur = conn.cursor()
    cur.execute("SELECT COALESCE(MAX(transaction_id), 0) FROM transactions")
    tid = cur.fetchone()[0]
    cur.execute("SELECT customer_id, merchant_id, country_code FROM customers")
    customers = cur.fetchall()
    cur.execute("SELECT minor_unit, currency_code FROM currencies")
    minor = {c: m for m, c in cur.fetchall()}

    def insert(cust, country, ccy, amount_units, status, when):
        nonlocal tid
        tid += 1
        cid, mid, _ = cust
        cur.execute("""INSERT INTO transactions (transaction_id, merchant_id, customer_id, payment_method_id,
                       amount_minor, currency_code, status, created_at, ip_country, device_type)
                       VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                    (tid, mid, cid, cid, max(1, int(amount_units * 10 ** minor[ccy])), ccy, status, when,
                     country, random.choice(["mobile", "desktop", "tablet"])))
        conn.commit()

    now = dt.datetime.now(dt.timezone.utc)
    for _ in range(a.n):
        c = random.choice(customers)
        home = c[2]
        country = home if random.random() < 0.95 else random.choice(COUNTRIES)
        ccy = CUR[home]
        amount = max(1.0, random.lognormvariate(0, 0.5) * BASE[ccy])
        status = random.choices(["succeeded", "failed", "refunded"], [90, 6, 4])[0]
        insert(c, country, ccy, amount, status, dt.datetime.now(dt.timezone.utc))
        if a.delay: time.sleep(a.delay)
    print(f"{a.n} paiements normaux insérés")

    if a.fraud:
        c = customers[41]                                  # un client précis, pour la démonstration
        ccy = CUR[c[2]]
        for i in range(3):                                 # quelques paiements habituels
            insert(c, c[2], ccy, BASE[ccy], "succeeded", now + dt.timedelta(seconds=i * 30))
        for i, country in enumerate(["US", "BR", "JP", "GB", "US", "BR", "JP", "DE"]):
            insert(c, country, ccy, BASE[ccy] * 14, "succeeded", now + dt.timedelta(minutes=2, seconds=i * 20))
        print(f"rafale de fraude insérée pour le client {c[0]} (11 paiements, 4 pays, montants x14)")
    conn.close()


if __name__ == "__main__":
    main()
