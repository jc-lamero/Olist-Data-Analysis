with source as (
    select * from {{ source('olist_raw', 'olist_geolocation') }}
),

dedup as (
    select
        geolocation_zip_code_prefix as zip_code_prefix,

        -- moyenne des coordonnées pour chaque ZIP
        avg(geolocation_lat) as latitude,
        avg(geolocation_lng) as longitude,

        -- city : initcap pour normaliser
        max(initcap(geolocation_city)) as city,

        -- state : uppercase pour normaliser
        max(upper(geolocation_state)) as state

    from source
    group by 1
)

select * from dedup
