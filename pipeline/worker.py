"""Worker du pipeline : lit les événements de la table outbox (CDC simulé) et les traite."""
import argparse, json, time
from common import pg_connect, mongo_database, load_reference, process_event


def run_batch(conn, db, ref, size=200):
    with conn.cursor() as cur:
        cur.execute("""SELECT event_id, payload FROM outbox_events WHERE processed_at IS NULL
                       ORDER BY event_id LIMIT %s FOR UPDATE SKIP LOCKED""", (size,))
        rows = cur.fetchall()
    done = errors = 0
    for event_id, payload in rows:
        ev = payload if isinstance(payload, dict) else json.loads(payload)
        try:
            process_event(ev, conn, db, ref)
            with conn.cursor() as cur:
                cur.execute("UPDATE outbox_events SET processed_at = now() WHERE event_id = %s", (event_id,))
            conn.commit()
            done += 1
        except Exception as exc:                       # rejet : on garde la trace et on continue
            conn.rollback()
            db.rejected_events.insert_one({"event_id": event_id, "error": str(exc), "payload": ev})
            with conn.cursor() as cur:
                cur.execute("UPDATE outbox_events SET processed_at = now() WHERE event_id = %s", (event_id,))
            conn.commit()
            errors += 1
    return done, errors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--once", action="store_true", help="traite les événements en attente puis s'arrête")
    ap.add_argument("--interval", type=float, default=2.0)
    a = ap.parse_args()
    conn = pg_connect(); db = mongo_database()
    with conn.cursor() as cur:
        ref = load_reference(cur)
    conn.commit()
    total = 0
    while True:
        done, errors = run_batch(conn, db, ref)
        total += done
        if done or errors:
            print(f"lot traité : {done} événements, {errors} rejets (total {total})", flush=True)
        if a.once and not (done or errors):
            break
        time.sleep(a.interval)


if __name__ == "__main__":
    main()
