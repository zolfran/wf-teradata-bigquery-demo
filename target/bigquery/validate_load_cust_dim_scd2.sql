-- Validation Harness: load_cust_dim_scd2
-- Run after the load completes to verify data quality.

DECLARE v_source_count INT64;
DECLARE v_target_current_count INT64;

-- =============================================================
-- CHECK 1: Row count comparison (staging customers vs current dimension records)
-- =============================================================
SET v_source_count = (
  SELECT COUNT(DISTINCT customer_id)
  FROM `edw_staging.stg_customer_master`
);

SET v_target_current_count = (
  SELECT COUNT(*)
  FROM `edw_core.dim_customer`
  WHERE is_current = TRUE
);

SELECT
  'ROW_COUNT_CHECK' AS check_name,
  v_source_count AS expected_count,
  v_target_current_count AS actual_count,
  CASE WHEN v_source_count = v_target_current_count THEN 'PASS' ELSE 'FAIL' END AS result;

-- =============================================================
-- CHECK 2: Schema comparison (column types match DDL)
-- =============================================================
SELECT
  'SCHEMA_CHECK' AS check_name,
  column_name,
  data_type,
  is_nullable,
  CASE
    WHEN column_name = 'customer_sk' AND data_type = 'INT64' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'customer_id' AND data_type = 'STRING' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'customer_name' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'customer_first_name' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'customer_last_name' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'customer_type_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'customer_segment' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'address_line_1' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'address_line_2' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'city_name' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'state_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'zip_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'country_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'phone_number' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'email_address' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'account_open_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'customer_since_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'effective_from_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'effective_to_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'is_current' AND data_type = 'BOOL' THEN 'PASS'
    WHEN column_name = 'load_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'load_timestamp' AND data_type = 'TIMESTAMP' THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_core.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'dim_customer'
ORDER BY ordinal_position;

-- =============================================================
-- CHECK 3: Key uniqueness (customer_sk must be unique across all records)
-- =============================================================
SELECT
  'SK_UNIQUENESS_CHECK' AS check_name,
  COUNT(*) AS duplicate_count,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT customer_sk, COUNT(*) AS cnt
  FROM `edw_core.dim_customer`
  GROUP BY customer_sk
  HAVING COUNT(*) > 1
);

-- Only one current record per customer_id
SELECT
  'BUSINESS_KEY_CURRENT_CHECK' AS check_name,
  COUNT(*) AS duplicate_count,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT customer_id, COUNT(*) AS cnt
  FROM `edw_core.dim_customer`
  WHERE is_current = TRUE
  GROUP BY customer_id
  HAVING COUNT(*) > 1
);

-- =============================================================
-- CHECK 4: Measure reconciliation (SCD2 integrity checks)
-- =============================================================
-- All current records must have effective_to_date = 9999-12-31
SELECT
  'EFF_DATE_INTEGRITY_CHECK' AS check_name,
  COUNT(*) AS violations,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM `edw_core.dim_customer`
WHERE is_current = TRUE
  AND effective_to_date <> DATE '9999-12-31';

-- All expired records must have is_current = FALSE
SELECT
  'EXPIRED_FLAG_CHECK' AS check_name,
  COUNT(*) AS violations,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM `edw_core.dim_customer`
WHERE effective_to_date < DATE '9999-12-31'
  AND is_current = TRUE;

-- =============================================================
-- CHECK 5: Null analysis on key columns
-- =============================================================
SELECT
  'NULL_CHECK' AS check_name,
  COUNTIF(customer_id IS NULL) AS null_customer_id,
  COUNTIF(customer_name IS NULL) AS null_customer_name,
  COUNTIF(effective_from_date IS NULL) AS null_eff_from,
  COUNTIF(effective_to_date IS NULL) AS null_eff_to,
  COUNTIF(is_current IS NULL) AS null_is_current,
  COUNT(*) AS total_rows,
  CASE
    WHEN COUNTIF(customer_id IS NULL) = 0
     AND COUNTIF(effective_from_date IS NULL) = 0
     AND COUNTIF(effective_to_date IS NULL) = 0
     AND COUNTIF(is_current IS NULL) = 0
    THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_core.dim_customer`;
