-- BigQuery Script: load_cust_dim_scd2
-- Converted from: legacy/bteq/load_cust_dim_scd2.bteq
-- Pattern: SCD Type 2 — detect changes, expire old records, insert new versions
-- Schedule: Daily at 07:00 UTC via Cloud Composer / Scheduled Query

DECLARE run_date DATE DEFAULT CURRENT_DATE();
DECLARE max_sk INT64;

BEGIN

  -- Step 1: Detect changed records (compare staging to current dimension)
  CREATE TEMP TABLE tmp_customer_changes AS
  SELECT
    stg.customer_id,
    stg.customer_name,
    stg.customer_first_name,
    stg.customer_last_name,
    stg.customer_type_code,
    stg.customer_segment,
    stg.address_line_1,
    stg.address_line_2,
    stg.city_name,
    stg.state_code,
    stg.zip_code,
    stg.country_code,
    stg.phone_number,
    stg.email_address,
    stg.account_open_date,
    stg.customer_since_date
  FROM `edw_staging.stg_customer_master` AS stg
  INNER JOIN `edw_core.dim_customer` AS dim
    ON stg.customer_id = dim.customer_id
    AND dim.is_current = TRUE
  WHERE
    IFNULL(stg.customer_name, '') <> IFNULL(dim.customer_name, '')
    OR IFNULL(stg.address_line_1, '') <> IFNULL(dim.address_line_1, '')
    OR IFNULL(stg.city_name, '') <> IFNULL(dim.city_name, '')
    OR IFNULL(stg.state_code, '') <> IFNULL(dim.state_code, '')
    OR IFNULL(stg.zip_code, '') <> IFNULL(dim.zip_code, '')
    OR IFNULL(stg.customer_segment, '') <> IFNULL(dim.customer_segment, '')
    OR IFNULL(stg.phone_number, '') <> IFNULL(dim.phone_number, '')
    OR IFNULL(stg.email_address, '') <> IFNULL(dim.email_address, '');

  -- Step 2: Expire current records that have changes
  UPDATE `edw_core.dim_customer`
  SET
    effective_end_date = DATE_SUB(run_date, INTERVAL 1 DAY),
    is_current = FALSE,
    load_date = run_date,
    load_timestamp = CURRENT_TIMESTAMP()
  WHERE customer_id IN (SELECT customer_id FROM tmp_customer_changes)
    AND is_current = TRUE;

  -- Step 3: Get current max surrogate key
  SET max_sk = (SELECT IFNULL(MAX(customer_sk), 0) FROM `edw_core.dim_customer`);

  -- Step 4: Insert new versions for changed records
  INSERT INTO `edw_core.dim_customer` (
    customer_sk,
    customer_id,
    customer_name,
    customer_first_name,
    customer_last_name,
    customer_type_code,
    customer_segment,
    address_line_1,
    address_line_2,
    city_name,
    state_code,
    zip_code,
    country_code,
    phone_number,
    email_address,
    account_open_date,
    customer_since_date,
    effective_start_date,
    effective_end_date,
    is_current,
    load_date,
    load_timestamp
  )
  SELECT
    max_sk + ROW_NUMBER() OVER (ORDER BY chg.customer_id),
    chg.customer_id,
    chg.customer_name,
    chg.customer_first_name,
    chg.customer_last_name,
    chg.customer_type_code,
    chg.customer_segment,
    chg.address_line_1,
    chg.address_line_2,
    chg.city_name,
    chg.state_code,
    chg.zip_code,
    chg.country_code,
    chg.phone_number,
    chg.email_address,
    chg.account_open_date,
    chg.customer_since_date,
    run_date,
    DATE '9999-12-31',
    TRUE,
    run_date,
    CURRENT_TIMESTAMP()
  FROM tmp_customer_changes AS chg;

  -- Step 5: Re-calculate max surrogate key after inserts
  SET max_sk = (SELECT IFNULL(MAX(customer_sk), 0) FROM `edw_core.dim_customer`);

  -- Step 6: Insert brand-new customers not yet in the dimension
  INSERT INTO `edw_core.dim_customer` (
    customer_sk,
    customer_id,
    customer_name,
    customer_first_name,
    customer_last_name,
    customer_type_code,
    customer_segment,
    address_line_1,
    address_line_2,
    city_name,
    state_code,
    zip_code,
    country_code,
    phone_number,
    email_address,
    account_open_date,
    customer_since_date,
    effective_start_date,
    effective_end_date,
    is_current,
    load_date,
    load_timestamp
  )
  SELECT
    max_sk + ROW_NUMBER() OVER (ORDER BY stg.customer_id),
    stg.customer_id,
    stg.customer_name,
    stg.customer_first_name,
    stg.customer_last_name,
    stg.customer_type_code,
    stg.customer_segment,
    stg.address_line_1,
    stg.address_line_2,
    stg.city_name,
    stg.state_code,
    stg.zip_code,
    stg.country_code,
    stg.phone_number,
    stg.email_address,
    stg.account_open_date,
    stg.customer_since_date,
    run_date,
    DATE '9999-12-31',
    TRUE,
    run_date,
    CURRENT_TIMESTAMP()
  FROM `edw_staging.stg_customer_master` AS stg
  WHERE stg.customer_id NOT IN (
    SELECT customer_id FROM `edw_core.dim_customer`
  );

EXCEPTION WHEN ERROR THEN
  SELECT @@error.message AS error_message;
  RAISE;
END;
