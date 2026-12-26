# Stripe : architecture de données unifiée (OLTP, OLAP, NoSQL)

Projet *From SQL to NoSQL* (bloc 2, certification Architecte en Intelligence Artificielle).
Il propose une architecture qui relie les transactions (PostgreSQL), l'analyse (schéma en étoile) et les données non structurées (MongoDB), avec une démonstration exécutable de détection de fraude.

## Vidéo de démonstration

[Voir la vidéo de démonstration](https://drive.google.com/file/d/1Sk01XJrkizMpp-Sc9e0Z7wr5-LeC_P4L/view?usp=sharing) : génération des paiements, traitement des événements (CDC simulé), réconciliation OLTP / entrepôt et alertes de fraude.

## Contenu

| Dossier | Contenu |
|---|---|
| `docs/` | Document d'architecture (Word) et présentation de 5 minutes (PowerPoint) |
| `schemas/` | Architecture globale, ERD OLTP, schéma en étoile OLAP, modèle NoSQL |
| `queries/` | 7 requêtes SQL métier (testées sur PostgreSQL 16) et 7 requêtes MongoDB |
| `sql/` | Scripts d'initialisation : modèle OLTP, entrepôt, données de référence, événements (CDC) |
| `pipeline/` | Démonstration : `producer.py`, `worker.py`, `report.py` |

## Architecture cible et démonstration

L'architecture cible (voir `docs/` et `schemas/schema_architecture.png`) utilise PostgreSQL, Debezium, Kafka, un traitement de flux, MongoDB, un entrepôt OLAP, Airflow et dbt.

La démonstration en garde l'essentiel, sur un poste de travail :

| Cible | Démonstration |
|---|---|
| PostgreSQL (OLTP) | PostgreSQL 16 : 11 tables, contraintes, index |
| Debezium + Kafka (CDC) | Table `outbox_events` alimentée par un déclencheur SQL ; `worker.py` lit les événements en attente |
| Traitement de flux | `worker.py` : features par client (fenêtre d'une heure, pays, panier moyen) et score de fraude |
| MongoDB | Collections `ml_features` et `fraud_alerts` |
| Entrepôt OLAP | Schéma `dwh` (étoile) dans PostgreSQL, alimenté en continu |
| Supervision et réconciliation | `report.py` compare OLTP et OLAP et liste les alertes |

Le score de fraude est un modèle à règles (vélocité, montant inhabituel, pays inhabituel, nombre de pays). Il illustre le branchement d'un modèle de machine learning ; il n'est pas entraîné.

## Lancer la démonstration

Prérequis : Docker Desktop et Python 3.10 ou plus.

```bash
# 1. Démarrer PostgreSQL et MongoDB (les scripts de sql/ s'exécutent automatiquement)
docker compose up -d

# 2. Installer les dépendances Python
python -m venv .venv
.venv\Scripts\activate          # Windows (PowerShell) ; sous Linux/macOS : source .venv/bin/activate
pip install -r requirements.txt

# 3. Générer 300 paiements normaux et une rafale de fraude
cd pipeline
python producer.py --n 300 --fraud

# 4. Traiter les événements (CDC simulé -> features, score, entrepôt, alertes)
python worker.py --once

# 5. Voir le résultat
python report.py
```

Résultat attendu : OLTP et OLAP à 311 lignes, écart 0, et une série d'alertes (8 lors de nos essais) toutes sur le client 42, avec des scores entre 0,85 et 1,00. Le nombre exact d'alertes dépend du rythme d'insertion.

Mode continu (pour une démonstration en direct), dans deux terminaux :

```bash
python worker.py                              # terminal 1 : tourne en continu
python producer.py --n 100 --delay 0.2 --fraud   # terminal 2
```

Pour repartir de zéro : `docker compose down -v` puis `docker compose up -d`.

## Requêtes

- `queries/stripe_requetes_sql.sql` : chiffre d'affaires par région, top marchands, fraude par pays, segmentation clients, moyenne mobile, remboursements, vélocité. Elles s'exécutent sur l'entrepôt de la démonstration (schéma `dwh`) une fois la démonstration lancée. Avant de les exécuter, lance `SET search_path = dwh, public;` puis `REFRESH MATERIALIZED VIEW dwh.agg_daily_merchant;` (les requêtes Q2, Q5 et Q6 lisent cette vue).
- `queries/stripe_requetes_mongodb.js` : à lancer avec `mongosh` sur la base `stripe_nosql`.

## Sécurité et conformité

Les choix (chiffrement, jetons de carte, e-mail haché, effacement, audit) sont détaillés dans `docs/Stripe_Architecture_Donnees.docx`. Les mots de passe de `docker-compose.yml` sont ceux d'une démonstration locale et ne doivent jamais servir en production.
