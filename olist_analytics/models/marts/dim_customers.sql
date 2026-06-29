with customers as (
    select * from {{ ref('stg_olist_customers') }}

),
orders as (
    select * from {{ ref('int_orders_enriched') }}
),

customer_orders as (
    select
        customer_unique_id,
        count(distinct orders.order_id) as nb_orders,
        sum(total_paid) as lifetime_value,
        min(ordered_at) as first_order_at,
        max(ordered_at) as last_order_at,
        avg(review_score) as avg_review_score
    from orders
    group by 1
),

final as (
    select 
    c.customer_unique_id,
    max(c.customer_state) as customer_state,
    max(c.customer_city) as customer_city,
    co.nb_orders,
    co.lifetime_value,
    co.first_order_at,
    co.last_order_at,
    co.avg_review_score,
    CASE
        WHEN co.nb_orders >= 3 THEN 'loyal'
        WHEN co.nb_orders = 2  THEN 'repeat'
        ELSE 'one time'
    END as customer_segment
    from customers c
    inner join customer_orders co
        on c.customer_unique_id = co.customer_unique_id
    group by
    c.customer_unique_id, co.nb_orders, co.lifetime_value, co.first_order_at, co.last_order_at, co.avg_review_score
    
)
SELECT * from final