-- une commande ne peut être livrée avant qu'elle n'ait été payée

SELECT
    order_id,
    ordered_at,
    delivered_to_customer_at,
FROM {{ ref('fct_orders')}}
where delivered_to_customer_at < ordered_at
