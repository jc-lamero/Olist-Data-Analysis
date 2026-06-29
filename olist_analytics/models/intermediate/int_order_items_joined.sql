with items as (
    select * from {{ ref('stg_olist_order_items') }}
),
products as (
    select * from {{ ref('stg_olist__products') }}
),
sellers as (
    select * from {{ ref('stg_olist__sellers') }}
),
category_translation as (
    select * from {{ ref('product_category_name_translation') }}
),
joined as (
    select
        items.order_id,
        items.product_id,
        items.order_item_id,
        items.seller_id,
        items.shipping_limit_at,
        items.item_price,
        items.freight_value,
        items.total_item_value,
        products.category_name_pt,
        coalesce(ct.product_category_name_english, products.category_name_pt, 'unknown') as category_name,
        products.weight_g,
        sellers.seller_city,
        sellers.seller_state
    from items
    left join products on items.product_id = products.product_id
    left join category_translation ct on products.category_name_pt = ct.product_category_name
    left join sellers on items.seller_id = sellers.seller_id
)
select * from joined
