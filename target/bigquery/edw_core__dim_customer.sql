-- BigQuery DDL: edw_core.dim_customer
-- Converted from: EDW_CORE.CUST_DIM (Teradata)
-- Conversion date: 2024-03-15

CREATE TABLE IF NOT EXISTS `edw_core.dim_customer` (
  customer_sk            INT64         NOT NULL,
  customer_id            STRING        NOT NULL,
  customer_name          STRING,
  customer_first_name    STRING,
  customer_last_name     STRING,
  customer_type_code     STRING,
  customer_segment       STRING,
  address_line_1         STRING,
  address_line_2         STRING,
  city_name              STRING,
  state_code             STRING,
  zip_code               STRING,
  country_code           STRING,
  phone_number           STRING,
  email_address          STRING,
  account_open_date      DATE,
  customer_since_date    DATE,
  effective_from_date    DATE          NOT NULL,
  effective_to_date      DATE          NOT NULL,
  is_current             BOOL,
  load_date              DATE,
  load_timestamp         TIMESTAMP
)
PARTITION BY DATE_TRUNC(effective_from_date, MONTH)
CLUSTER BY customer_id, is_current
OPTIONS(
  description = 'Customer dimension table with SCD Type 2 history tracking.',
  labels = [('source_system', 'teradata'), ('migration_batch', 'batch_001')]
);
