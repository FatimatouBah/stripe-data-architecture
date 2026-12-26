// =====================================================
// Stripe - Index et requêtes MongoDB (mongosh)
// =====================================================

// ---- Index ----
db.sessions.createIndex({ customer_id: 1, started_at: -1 });
db.sessions.createIndex({ "events.type": 1, started_at: -1 });
db.logs.createIndex({ ts: 1 }, { expireAfterSeconds: 7776000 });   // purge automatique à 90 jours
db.logs.createIndex({ service: 1, level: 1, ts: -1 });
db.customer_feedback.createIndex({ merchant_id: 1, created_at: -1 });
db.customer_feedback.createIndex({ text: "text" });                // recherche plein texte
db.fraud_alerts.createIndex({ status: 1, score: -1, created_at: -1 });
db.fraud_alerts.createIndex({ customer_id: 1 });

// ---- M1. Fraude : alertes ouvertes les plus risquées ----
db.fraud_alerts.find({ status: "open", score: { $gte: 0.8 } })
  .sort({ score: -1, created_at: -1 })
  .limit(20);

// ---- M2. Fraude : clients vus dans 4 pays ou plus sur 7 jours ----
db.ml_features.find(
  { $expr: { $gte: [{ $size: "$countries_7d" }, 4] } },
  { _id: 1, distinct_ip_24h: 1, countries_7d: 1 }
);

// ---- M3. Personnalisation : entonnoir de conversion (sessions des 30 derniers jours) ----
db.sessions.aggregate([
  { $match: { started_at: { $gte: new Date(Date.now() - 30 * 24 * 3600 * 1000) } } },
  { $unwind: "$events" },
  { $match: { "events.type": { $in: ["view_pricing", "start_checkout", "payment_succeeded"] } } },
  { $group: { _id: "$events.type", sessions: { $addToSet: "$_id" } } },
  { $project: { etape: "$_id", nb_sessions: { $size: "$sessions" }, _id: 0 } },
  { $sort: { nb_sessions: -1 } }
]);

// ---- M4. Satisfaction : note moyenne par marchand sur 30 jours ----
db.customer_feedback.aggregate([
  { $match: { created_at: { $gte: new Date(Date.now() - 30 * 24 * 3600 * 1000) } } },
  { $group: { _id: "$merchant_id", note_moyenne: { $avg: "$rating" }, nb_avis: { $sum: 1 } } },
  { $match: { nb_avis: { $gte: 20 } } },
  { $sort: { note_moyenne: 1 } },
  { $limit: 10 }
]);

// ---- M5. Scoring temps réel : lecture des features d'un client (accès par _id) ----
// (client 42 = client de la rafale de fraude générée par la démonstration)
db.ml_features.findOne(
  { _id: 42 },
  { tx_count_1h: 1, tx_count_24h: 1, avg_amount_30d: 1, distinct_ip_24h: 1, countries_7d: 1 }
);

// ---- M6. Enquête : alertes d'un client avec ses features (jointure par référence) ----
db.fraud_alerts.aggregate([
  { $match: { customer_id: 42 } },
  { $lookup: { from: "ml_features", localField: "customer_id", foreignField: "_id", as: "features" } },
  { $unwind: "$features" },
  { $project: { transaction_id: 1, score: 1, status: 1, "features.avg_amount_30d": 1, "features.countries_7d": 1 } }
]);

// ---- M7. Opérations : erreurs applicatives par service sur la dernière heure ----
db.logs.aggregate([
  { $match: { level: "ERROR", ts: { $gte: new Date(Date.now() - 3600 * 1000) } } },
  { $group: { _id: "$service", nb_erreurs: { $sum: 1 } } },
  { $sort: { nb_erreurs: -1 } }
]);
