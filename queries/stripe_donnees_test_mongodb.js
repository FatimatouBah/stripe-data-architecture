// =====================================================
// Stripe - Donnees d'exemple pour les collections que la demonstration ne remplit pas
// (sessions, logs, customer_feedback). A lancer avant les requetes M3, M4 et M7.
// Les collections ml_features et fraud_alerts sont remplies par worker.py.
// =====================================================
db.sessions.deleteMany({});
db.logs.deleteMany({});
db.customer_feedback.deleteMany({});

const DAY = 24 * 3600 * 1000;

// Sessions : entonnoir pricing -> checkout -> paiement (environ 100 / 60 / 30)
const sessions = [];
for (let i = 0; i < 100; i++) {
  const events = [{ type: "view_pricing" }];
  if (i < 60) events.push({ type: "start_checkout" });
  if (i < 30) events.push({ type: "payment_succeeded" });
  sessions.push({ customer_id: 1 + (i % 50), started_at: new Date(Date.now() - Math.floor(Math.random() * 29 * DAY)), events: events });
}
db.sessions.insertMany(sessions);

// Journaux applicatifs sur la derniere heure
const services = ["api", "webhooks", "billing"];
const logs = [];
for (let i = 0; i < 120; i++) {
  logs.push({
    ts: new Date(Date.now() - Math.floor(Math.random() * 3000 * 1000)),
    service: services[i % 3],
    level: (i % 3 === 0 || i % 5 === 0) ? "ERROR" : "INFO",
    message: "evenement de demonstration " + i
  });
}
db.logs.insertMany(logs);

// Avis clients : 5 marchands, 25 avis chacun (M4 exige au moins 20 avis)
const textes = ["livraison rapide", "service client lent", "paiement simple", "erreur au paiement", "tres satisfait"];
const avis = [];
for (let m = 1; m <= 5; m++) {
  for (let k = 0; k < 25; k++) {
    avis.push({
      merchant_id: m,
      rating: Math.max(1, Math.min(5, Math.round(m + 1 + (Math.random() * 2 - 1)))),
      text: textes[(m + k) % textes.length],
      created_at: new Date(Date.now() - Math.floor(Math.random() * 29 * DAY))
    });
  }
}
db.customer_feedback.insertMany(avis);

print("sessions : " + db.sessions.countDocuments() + ", logs : " + db.logs.countDocuments() + ", avis : " + db.customer_feedback.countDocuments());
