-- Validation Harness: load_acct_txns_daily
-- Run after the load completes to verify data quality.

DECLARE run_date DATE DEFAULT DATE_SUB(CURRENT_DATE(), INTERVAL 1 DAY);
DECLARE source_count INT64;
DECLARE target_count INT64;

-- =============================================================
-- CHECK 1: Row count comparison
-- =============================================================
SET source_count = (
  SELECT COUNT(*)
  FROM (
    SELECT
      account_id,
      transaction_date,
      transaction_type_code
    FROM `edw_staging.transaction_detail_staging`
    WHERE transaction_date = run_date
      AND transaction_status_code = 'C'
    GROUP BY account_id, transaction_date, transaction_type_code
  )
);

SET target_count = (
  SELECT COUNT(*)
  FROM `edw_core.fct_account_transactions_daily`
  WHERE transaction_date = run_date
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
    WHEN column_name = 'transaction_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'transaction_type_code' AND data_type = 'STRING' THEN 'PASS'
    WHEN column_name = 'transaction_count' AND data_type = 'INT64' THEN 'PASS'
    WHEN column_name = 'transaction_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'debit_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'credit_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'net_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'load_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'load_timestamp' AND data_type = 'TIMESTAMP' THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_core.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'fct_account_transactions_daily'
ORDER BY ordinal_position;

-- =============================================================
-- CHECK 3: Key uniqueness (account_id + transaction_date + transaction_type_code)
-- =============================================================
SELECT
  'KEY_UNIQUENESS_CHECK' AS check_name,
  COUNT(*) AS duplicate_count,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT account_id, transaction_date, transaction_type_code, COUNT(*) AS cnt
  FROM `edw_core.fct_account_transactions_daily`
  WHERE transaction_date = run_date
  GROUP BY account_id, transaction_date, transaction_type_code
  HAVING COUNT(*) > 1
);

-- =============================================================
-- CHECK 4: Null analysis on key columns
-- =============================================================
SELECT
  'NULL_CHECK' AS check_name,
  COUNTIF(transaction_amount IS NULL) AS null_transaction_amount,
  COUNTIF(debit_amount IS NULL) AS null_debit_amount,
  COUNTIF(credit_amount IS NULL) AS null_credit_amount,
  COUNTIF(net_amount IS NULL) AS null_net_amount,
  COUNT(*) AS total_rows,
  CASE
    WHEN COUNTIF(transaction_amount IS NULL) = 0
     AND COUNTIF(net_amount IS NULL) = 0
    THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_core.fct_account_transactions_daily`
WHERE transaction_date = run_date;

-- =============================================================
-- CHECK 5: Measure reconciliation (sum of transaction_amount and net_amount)
-- =============================================================
SELECT
  'TRANSACTION_AMOUNT_SUM_CHECK' AS check_name,
  source_sum,
  target_sum,
  ABS(source_sum - target_sum) AS difference,
  CASE
    WHEN ABS(source_sum - target_sum) < 0.01 THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM (
  SELECT
    (SELECT IFNULL(SUM(transaction_amount), 0)
     FROM `edw_staging.transaction_detail_staging`
     WHERE transaction_date = run_date
       AND transaction_status_code = 'C') AS source_sum,
    (SELECT IFNULL(SUM(transaction_amount), 0)
     FROM `edw_core.fct_account_transactions_daily`
     WHERE transaction_date = run_date) AS target_sum
);

SELECT
  'NET_AMOUNT_SUM_CHECK' AS check_name,
  source_sum,
  target_sum,
  ABS(source_sum - target_sum) AS difference,
  CASE
    WHEN ABS(source_sum - target_sum) < 0.01 THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM (
  SELECT
    (SELECT IFNULL(SUM(transaction_amount), 0)
     FROM `edw_staging.transaction_detail_staging`
     WHERE transaction_date = run_date
       AND transaction_status_code = 'C') AS source_sum,
    (SELECT IFNULL(SUM(net_amount), 0)
     FROM `edw_core.fct_account_transactions_daily`
     WHERE transaction_date = run_date) AS target_sum
);
