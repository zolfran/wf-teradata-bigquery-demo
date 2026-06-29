-- Validation Harness: load_cust_dim_scd2
-- Run after the load completes to verify data quality.

DECLARE run_date DATE DEFAULT CURRENT_DATE();
DECLARE source_count INT64;
DECLARE target_new_count INT64;

-- =============================================================
-- CHECK 1: Row count comparison (new + changed rows today)
-- =============================================================
SET source_count = (
  SELECT COUNT(*)
  FROM `edw_staging.stg_customer_master`
);

SET target_new_count = (
  SELECT COUNT(*)
  FROM `edw_core.dim_customer`
  WHERE effective_start_date = run_date
    AND is_current = TRUE
);

SELECT
  'ROW_COUNT_CHECK' AS check_name,
  source_count AS source_total_customers,
  target_new_count AS target_records_loaded_today,
  (SELECT COUNT(DISTINCT customer_id) FROM `edw_core.dim_customer`) AS target_distinct_customers,
  CASE
    WHEN target_new_count > 0 THEN 'PASS'
    ELSE 'REVIEW'
  END AS result,
  'New/changed records inserted today should be > 0 if staging has data' AS note;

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
    WHEN column_name = 'effective_start_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'effective_end_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'is_current' AND data_type = 'BOOL' THEN 'PASS'
    WHEN column_name = 'load_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'load_timestamp' AND data_type = 'TIMESTAMP' THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_core.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'dim_customer'
ORDER BY ordinal_position;

-- =============================================================
-- CHECK 3: Key uniqueness (customer_sk is unique)
-- =============================================================
SELECT
  'KEY_UNIQUENESS_SK' AS check_name,
  COUNT(*) AS duplicate_count,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT customer_sk, COUNT(*) AS cnt
  FROM `edw_core.dim_customer`
  GROUP BY customer_sk
  HAVING COUNT(*) > 1
);

-- Business key uniqueness: only one current record per customer_id
SELECT
  'KEY_UNIQUENESS_BK_CURRENT' AS check_name,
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
-- CHECK 4: Null analysis on key columns
-- =============================================================
SELECT
  'NULL_CHECK' AS check_name,
  COUNTIF(customer_id IS NULL) AS null_customer_id,
  COUNTIF(customer_name IS NULL) AS null_customer_name,
  COUNTIF(effective_start_date IS NULL) AS null_effective_start_date,
  COUNTIF(is_current IS NULL) AS null_is_current,
  COUNT(*) AS total_rows,
  CASE
    WHEN COUNTIF(customer_id IS NULL) = 0
     AND COUNTIF(effective_start_date IS NULL) = 0
     AND COUNTIF(is_current IS NULL) = 0
    THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM `edw_core.dim_customer`;

-- =============================================================
-- CHECK 5: Measure reconciliation (distinct customer count)
-- =============================================================
SELECT
  'CUSTOMER_COUNT_RECONCILIATION' AS check_name,
  source_distinct,
  target_distinct,
  ABS(source_distinct - target_distinct) AS difference,
  CASE
    WHEN source_distinct = target_distinct THEN 'PASS'
    WHEN ABS(source_distinct - target_distinct) <= GREATEST(1, CAST(source_distinct * 0.0001 AS INT64)) THEN 'REVIEW'
    ELSE 'FAIL'
  END AS result
FROM (
  SELECT
    (SELECT COUNT(DISTINCT customer_id)
     FROM `edw_staging.stg_customer_master`) AS source_distinct,
    (SELECT COUNT(DISTINCT customer_id)
     FROM `edw_core.dim_customer`
     WHERE is_current = TRUE) AS target_distinct
);

-- SCD2 integrity: expired records should have effective_end_date < '9999-12-31'
SELECT
  'SCD2_INTEGRITY_CHECK' AS check_name,
  COUNTIF(is_current = FALSE AND effective_end_date = DATE '9999-12-31') AS invalid_expired_rows,
  COUNTIF(is_current = TRUE AND effective_end_date <> DATE '9999-12-31') AS invalid_current_rows,
  CASE
    WHEN COUNTIF(is_current = FALSE AND effective_end_date = DATE '9999-12-31') = 0
     AND COUNTIF(is_current = TRUE AND effective_end_date <> DATE '9999-12-31') = 0
    THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM `edw_core.dim_customer`;
