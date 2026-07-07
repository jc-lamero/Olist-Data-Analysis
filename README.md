# Olist E-commerce — Pipeline ELT avec dbt & Snowflake

Pipeline ELT complet transformant les données brutes d'un marketplace e-commerce brésilien (Olist) en tables analytiques prêtes pour la BI : segmentation client, performance des ventes, fiabilité de livraison.

Projet réalisé en suivant le tutoriel *" DBT Tutorial Course | End-To-End Project"* (JULIEN SERRE Le decordeur), complété par ma propre documentation et compréhension des concepts

## 🎯 Objectif métier

Répondre à des questions business concrètes à partir des données de commandes Olist :
- Quels clients génèrent le plus de valeur (lifetime value, fréquence d'achat) ?
- Les délais de livraison promis sont-ils respectés ?
- Quelles catégories de produits et quels vendeurs performent le mieux ?

## 🏗️ Architecture

```
Amazon S3 (CSV bruts)
        │
        ▼
Snowflake — schéma RAW (COPY INTO)
        │
        ▼  [dbt]
┌─────────────────────────────────────────────┐
│  STAGING        nettoyage, typage, renommage │
├─────────────────────────────────────────────┤
│  INTERMEDIATE   jointures, agrégations       │
├─────────────────────────────────────────────┤
│  MARTS          faits & dimensions (BI)      │
└─────────────────────────────────────────────┘
```

**Pourquoi 3 couches et pas 2 ?** La couche `intermediate` isole la logique métier réutilisable (agréger les paiements par commande, joindre articles + produits + vendeurs) de la couche `marts` qui assemble ces blocs en tables finales orientées analyse. Sans elle, des calculs comme `total_paid` ou `category_name` seraient dupliqués dans plusieurs models de marts — ici ils sont calculés une seule fois et réutilisés.

## 🛠️ Stack technique

| Outil | Rôle |
|---|---|
| **Amazon S3** | Stockage des fichiers CSV bruts |
| **Snowflake** | Data warehouse cloud (rôle `TRANSFORM`, warehouse `TRANSFORM_WH`) |
| **dbt** | Transformation, tests, documentation, lineage |
| **dbt_utils** | Package pour la génération de clés de substitution (`generate_surrogate_key`) |

## 📂 Structure du projet

```
olist_analytics/
├── models/
│   ├── staging/
│   │   ├── _olist_sources.yml      # déclaration des tables RAW + tests sur colonnes sources
│   │   ├── _olist_models.yml       # tests sur les models de staging
│   │   ├── stg_olist__orders.sql
│   │   ├── stg_olist_customers.sql
│   │   ├── stg_olist__products.sql
│   │   ├── stg_olist__sellers.sql
│   │   ├── stg_olist_order_items.sql
│   │   ├── stg_olist__order_payments.sql
│   │   ├── stg_olist__order_reviews.sql
│   │   └── stg_olist__geolocation.sql
│   ├── intermediate/
│   │   ├── int_order_items_joined.sql
│   │   ├── int_payments_aggregated.sql
│   │   └── int_orders_enriched.sql
│   └── marts/
│       ├── _marts_models.yml       # tests sur les tables finales
│       ├── fct_orders.sql
│       ├── fct_order_items.sql
│       ├── dim_customers.sql
│       ├── dim_products.sql
│       └── dim_sellers.sql
├── snapshots/
│   └── orders_snapshots.sql        # SCD Type 2 sur order_status
├── seeds/
│   └── product_category_name_translation.csv
└── tests/
    └── assert_delivery_after_order.sql
```

## ⚙️ Materializations par couche

Configurées globalement dans `dbt_project.yml`, avec un schéma Snowflake dédié par couche :

```yaml
models:
  olist_analytics:
    staging:
      +materialized: view
      +schema: staging
    intermediate:
      +materialized: ephemeral
      +schema: intermediate
    marts:
      +materialized: table
      +schema: marts
```

| Couche | Materialization | Pourquoi |
|---|---|---|
| `staging` | `view` | Pas de stockage de données dupliquées ; toujours à jour avec la source |
| `intermediate` | `ephemeral` | Logique de calcul intermédiaire, injectée en CTE — n'a pas besoin d'exister en tant que table interrogeable |
| `marts` | `table` | Performance de lecture pour la BI ; `fct_order_items` surcharge ce réglage en `incremental` (voir ci-dessous) |

## 🔍 Détail des couches

### Staging — `stg_*`

Une vue par table source. Renomme les colonnes (`order_purchase_timestamp` → `ordered_at`), type les champs, ne fait **aucune jointure**. C'est la frontière propre entre les données brutes et la logique métier.

### Intermediate — `int_*`

Trois models **`ephemeral`** (voir `dbt_project.yml`) qui factorisent la logique réutilisée par plusieurs marts. Matérialisés en `ephemeral`, ils n'existent **jamais physiquement dans Snowflake** — dbt les injecte comme CTE (`WITH ... AS (...)`) directement dans le SQL compilé des marts qui les référencent via `ref()`. Choix cohérent : ce sont des étapes de calcul intermédiaires, pas des tables qu'un outil BI a besoin d'interroger directement.

- **`int_payments_aggregated`** — une commande peut avoir plusieurs lignes de paiement (plusieurs cartes, plusieurs échéances). Ce model agrège tout ça en une ligne par commande (`total_paid`, `max_installments`).
- **`int_order_items_joined`** — joint chaque article de commande à son produit, sa catégorie traduite en anglais (`COALESCE` avec repli sur le nom portugais puis `'unknown'`), et son vendeur.
- **`int_orders_enriched`** — la table pivot : combine commandes, clients, paiements agrégés et note moyenne de review, et calcule les métriques de délai (`delivery_days`, `delivery_vs_estimate_days` via `DATEDIFF`).

### Marts — `dim_*` / `fct_*`

Tables finales consommées par les outils BI :

- **`fct_orders`** — une ligne par commande, avec des flags métier calculés (`is_delivered_on_time`, `is_delivered`).
- **`fct_order_items`** — grain le plus fin (un article de commande). **Matérialisé en `incremental`** avec une clé de substitution générée par `dbt_utils.generate_surrogate_key`, et un filtre `is_incremental()` sur `ordered_at` pour ne traiter que les nouvelles commandes à chaque run.
- **`dim_customers`** — segmentation `loyal` / `repeat` / `one_time` selon le nombre de commandes, plus `lifetime_value` et note moyenne.
- **`dim_products`** / **`dim_sellers`** — statistiques de vente agrégées (volume, chiffre d'affaires, frais de port moyens) par produit et par vendeur.

## ✅ Qualité des données

**Tests sur les sources ET sur le staging** — les colonnes clés (`order_id`, `customer_id`, `product_id`, `seller_id`) sont testées (`unique`, `not_null`) à deux niveaux : directement sur les tables `RAW` (sources.yml) et de nouveau sur les models de staging. Cette redondance volontaire permet d'isoler l'origine d'un problème : si le test échoue sur la source, le problème vient des données brutes ; s'il échoue seulement après le staging, l'erreur a été introduite par la transformation.

**Tests génériques** (déclarés en YAML, appliqués aux colonnes) :
- `unique`, `not_null` sur les clés
- `relationships` — intégrité référentielle entre models (ex : `customer_id` de `stg_olist__orders` doit exister dans `stg_olist__customers` ; `customer_unique_id` de `fct_orders` doit exister dans `dim_customers`)
- `accepted_values` — utilisé à deux niveaux de granularité croissante :
  - sur `order_status` (staging) : restreint aux 8 statuts métier valides (`created`, `approved`, `invoiced`, `processing`, `shipped`, `delivered`, `canceled`, `unavailable`)
  - sur `review_score` (staging et marts) : n'autorise que `[1, 2, 3, 4, 5]`, avec `quote: false` (valeurs numériques, pas de guillemets SQL) et, dans les marts, un filtre `where: "review_score is not null"` pour ignorer les commandes sans review plutôt que de les faire échouer
  - sur `customer_segment` (marts) : restreint à `['loyal', 'repeat', 'one_time']` — vérifie que la logique de segmentation dans `dim_customers.sql` ne produit jamais de valeur inattendue

**Test singulier** — `assert_delivery_after_order.sql` : une requête SQL qui vérifie qu'aucune commande n'a une date de livraison antérieure à sa date de commande (incohérence temporelle). Le test passe si la requête ne retourne aucune ligne.

**Snapshot** — `orders_snapshot.sql` implémente une SCD Type 2 sur `order_status` via la stratégie `check` (pas de colonne `updated_at` fiable dans la source, donc dbt recalcule un hash de `check_cols` à chaque run pour détecter un changement). Conserve l'historique des transitions de statut d'une commande (created → approved → shipped → delivered) avec horodatage de validité (`dbt_valid_from` / `dbt_valid_to`).

## 🚀 Comment lancer le projet

```bash
# Installer les dépendances (dbt_utils inclus)
dbt deps

# Vérifier la connexion à Snowflake
dbt debug

# Construire tout le pipeline (staging → intermediate → marts)
dbt run

# Lancer les snapshots SCD Type 2
dbt snapshot

# Lancer les tests de qualité
dbt test

# Générer et consulter la documentation (lineage graph interactif)
dbt docs generate
dbt docs serve
```

## 📊 Lineage

`dbt docs serve` génère un graphe de dépendances interactif montrant le flux complet source → staging → intermediate → marts, généré automatiquement à partir des `ref()` utilisés dans chaque model.

## ⚠️ Sécurité

Les identifiants AWS et Snowflake utilisés pendant le développement ne sont jamais commités. Configuration via `profiles.yml` (exclu du versioning par `.gitignore`) et variables d'environnement.
