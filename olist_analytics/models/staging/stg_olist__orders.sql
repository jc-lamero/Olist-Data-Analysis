with source as (
    select * from {{ source('olist_raw', 'olist_orders') }}
),

renamed as (
    select
        -- clés
        order_id,
        customer_id,

        -- attribut
        order_status,

        order_purchase_timestamp        as ordered_at,
        order_approved_at               as approved_at,
        order_delivered_carrier_date    as delivered_to_carrier_at,
        order_delivered_customer_date   as delivered_to_customer_at,
        order_estimated_delivery_date   as estimated_delivery_at
    from source
)

select * from renamed


