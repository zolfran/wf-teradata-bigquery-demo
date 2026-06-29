-- BigQuery Script: load_cust_dim_scd2
-- Converted from: legacy/bteq/load_cust_dim_scd2.bteq
-- Pattern: SCD Type 2 (expire old + insert new version + insert new customers)
-- Schedule: Daily at 07:00 UTC via Cloud Composer (after staging loads)

DECLARE v_max_sk INT64;

BEGIN

  -- Step 1: Expire current records that have changes in tracked fields
  UPDATE `edw_core.dim_customer` AS dim
  SET
    dim.effective_to_date = DATE_ADD(CURRENT_DATE(), INTERVAL -1 DAY),
    dim.is_current = FALSE,
    dim.load_date = CURRENT_DATE(),
    dim.load_timestamp = CURRENT_TIMESTAMP()
  FROM `edw_staging.stg_customer_master` AS stg
  WHERE stg.customer_id = dim.customer_id
    AND dim.is_current = TRUE
    AND (
      COALESCE(stg.customer_name, '') <> COALESCE(dim.customer_name, '')
      OR COALESCE(stg.address_line_1, '') <> COALESCE(dim.address_line_1, '')
      OR COALESCE(stg.city_name, '') <> COALESCE(dim.city_name, '')
      OR COALESCE(stg.state_code, '') <> COALESCE(dim.state_code, '')
      OR COALESCE(stg.zip_code, '') <> COALESCE(dim.zip_code, '')
      OR COALESCE(stg.customer_segment, '') <> COALESCE(dim.customer_segment, '')
      OR COALESCE(stg.phone_number, '') <> COALESCE(dim.phone_number, '')
      OR COALESCE(stg.email_address, '') <> COALESCE(dim.email_address, '')
    );

  -- Step 2: Get current max surrogate key for new record generation
  SET v_max_sk = (
    SELECT COALESCE(MAX(customer_sk), 0) FROM `edw_core.dim_customer`
  );

  -- Step 3: Insert new versions for changed records (those just expired)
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
    effective_from_date,
    effective_to_date,
    is_current,
    load_date,
    load_timestamp
  )
  SELECT
    v_max_sk + ROW_NUMBER() OVER (ORDER BY stg.customer_id),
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
    CURRENT_DATE(),
    DATE '9999-12-31',
    TRUE,
    CURRENT_DATE(),
    CURRENT_TIMESTAMP()
  FROM `edw_staging.stg_customer_master` AS stg
  INNER JOIN `edw_core.dim_customer` AS dim
    ON stg.customer_id = dim.customer_id
    AND dim.is_current = FALSE
    AND dim.effective_to_date = DATE_ADD(CURRENT_DATE(), INTERVAL -1 DAY)
  WHERE (
    COALESCE(stg.customer_name, '') <> COALESCE(dim.customer_name, '')
    OR COALESCE(stg.address_line_1, '') <> COALESCE(dim.address_line_1, '')
    OR COALESCE(stg.city_name, '') <> COALESCE(dim.city_name, '')
    OR COALESCE(stg.state_code, '') <> COALESCE(dim.state_code, '')
    OR COALESCE(stg.zip_code, '') <> COALESCE(dim.zip_code, '')
    OR COALESCE(stg.customer_segment, '') <> COALESCE(dim.customer_segment, '')
    OR COALESCE(stg.phone_number, '') <> COALESCE(dim.phone_number, '')
    OR COALESCE(stg.email_address, '') <> COALESCE(dim.email_address, '')
  );

  -- Step 4: Update max SK after changed record inserts
  SET v_max_sk = (
    SELECT COALESCE(MAX(customer_sk), 0) FROM `edw_core.dim_customer`
  );

  -- Step 5: Insert brand-new customers (not in dimension yet)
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
    effective_from_date,
    effective_to_date,
    is_current,
    load_date,
    load_timestamp
  )
  SELECT
    v_max_sk + ROW_NUMBER() OVER (ORDER BY stg.customer_id),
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
    CURRENT_DATE(),
    DATE '9999-12-31',
    TRUE,
    CURRENT_DATE(),
    CURRENT_TIMESTAMP()
  FROM `edw_staging.stg_customer_master` AS stg
  WHERE stg.customer_id NOT IN (
    SELECT customer_id FROM `edw_core.dim_customer`
  );

EXCEPTION WHEN ERROR THEN
  SELECT @@error.message AS error_message;
  RAISE;
END;
