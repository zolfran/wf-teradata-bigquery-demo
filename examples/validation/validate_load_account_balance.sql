-- Validation Harness: load_account_balance
-- Run after the load completes to verify data quality.

DECLARE run_date DATE DEFAULT CURRENT_DATE();
DECLARE source_count INT64;
DECLARE target_count INT64;

-- =============================================================
-- CHECK 1: Row count comparison
-- =============================================================
SET source_count = (
  SELECT COUNT(*)
  FROM `edw_staging.account_balance_feed`
  WHERE account_id IS NOT NULL
    AND balance_date IS NOT NULL
);

SET target_count = (
  SELECT COUNT(*)
  FROM `edw_staging.stg_account_balance`
  WHERE balance_date = run_date
);

SELECT
  'ROW_COUNT_CHECK' AS check_name,
  source_count AS expected_count,
  target_count AS actual_count,
  CASE WHEN source_count = target_count THEN 'PASS' ELSE 'FAIL' END AS result;

-- =============================================================
-- CHECK 2: Schema comparison (column types match DDL)
-- =============================================================
SELECT
  'SCHEMA_CHECK' AS check_name,
  column_name,
  data_type,
  is_nullable,
  CASE
    WHEN column_name = 'account_id' AND data_type = 'INT64' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'balance_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'ledger_balance' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'available_balance' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'hold_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'account_status_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'source_system_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'load_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'load_timestamp' AND data_type = 'TIMESTAMP' THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_staging.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'stg_account_balance'
ORDER BY ordinal_position;

-- =============================================================
-- CHECK 3: Key uniqueness (account_id + balance_date)
-- =============================================================
SELECT
  'KEY_UNIQUENESS_CHECK' AS check_name,
  COUNT(*) AS duplicate_count,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT account_id, balance_date, COUNT(*) AS cnt
  FROM `edw_staging.stg_account_balance`
  WHERE balance_date = run_date
  GROUP BY account_id, balance_date
  HAVING COUNT(*) > 1
);

-- =============================================================
-- CHECK 4: Null analysis on key columns
-- =============================================================
SELECT
  'NULL_CHECK' AS check_name,
  COUNTIF(ledger_balance IS NULL) AS null_ledger_balance,
  COUNTIF(available_balance IS NULL) AS null_available_balance,
  COUNTIF(account_status_code IS NULL) AS null_account_status,
  COUNT(*) AS total_rows,
  CASE
    WHEN COUNTIF(ledger_balance IS NULL) = 0
     AND COUNTIF(available_balance IS NULL) = 0
    THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_staging.stg_account_balance`
WHERE balance_date = run_date;

-- =============================================================
-- CHECK 5: Measure reconciliation (sum of ledger balance)
-- =============================================================
SELECT
  'BALANCE_SUM_CHECK' AS check_name,
  source_sum,
  target_sum,
  ABS(source_sum - target_sum) AS difference,
  CASE
    WHEN ABS(source_sum - target_sum) < 0.01 THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM (
  SELECT
    (SELECT IFNULL(SUM(CAST(ledger_balance AS NUMERIC)), 0)
     FROM `edw_staging.account_balance_feed`
     WHERE account_id IS NOT NULL AND balance_date IS NOT NULL) AS source_sum,
    (SELECT IFNULL(SUM(ledger_balance), 0)
     FROM `edw_staging.stg_account_balance`
     WHERE balance_date = run_date) AS target_sum
);
