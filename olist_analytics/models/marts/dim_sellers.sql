WITH sellers as (
    SELECT * FROM {{ ref('stg_olist__sellers') }}
),
seller_stats as (
    SELECT
        seller_id,
        count(distinct order_id) as nb_orders,
        sum(item_price) as total_revenue,
        avg(freight_value) as avg_freight
    FROM {{ ref('int_order_items_joined') }}
    GROUP BY 1
),

final as (
    SELECT
        s.seller_id,
        s.seller_city,
        s.seller_state,
        ss.nb_orders,
        ss.total_revenue,
        ss.avg_freight
    FROM sellers s
    LEFT JOIN seller_stats ss on s.seller_id = ss.seller_id
)
SELECT * FROM final
