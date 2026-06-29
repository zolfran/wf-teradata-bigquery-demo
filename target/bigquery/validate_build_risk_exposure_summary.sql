-- Validation Harness: build_risk_exposure_summary
-- Run after the load completes to verify data quality.

DECLARE v_report_date DATE;
DECLARE source_count INT64;
DECLARE target_count INT64;

SET v_report_date = (
  SELECT MAX(snapshot_date)
  FROM `edw_core.fct_loan_portfolio_monthly`
);

-- =============================================================
-- CHECK 1: Row count comparison (source loan count vs target groups)
-- =============================================================
SET source_count = (
  SELECT COUNT(DISTINCT CONCAT(region_code, '|', product_code, '|', risk_rating_code))
  FROM `edw_core.fct_loan_portfolio_monthly`
  WHERE snapshot_date = v_report_date
);

SET target_count = (
  SELECT COUNT(*)
  FROM `edw_datamart.rpt_risk_exposure_summary`
  WHERE report_date = v_report_date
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
    WHEN column_name = 'report_date' AND data_type = 'DATE' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'region_code' AND data_type = 'STRING' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'product_code' AND data_type = 'STRING' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'risk_rating_code' AND data_type = 'STRING' AND is_nullable = 'NO' THEN 'PASS'
    WHEN column_name = 'total_exposure_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'secured_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'unsecured_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'weighted_average_rate' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'weighted_average_ltv' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'loan_count' AND data_type = 'INT64' THEN 'PASS'
    WHEN column_name = 'delinquency_30_count' AND data_type = 'INT64' THEN 'PASS'
    WHEN column_name = 'delinquency_60_count' AND data_type = 'INT64' THEN 'PASS'
    WHEN column_name = 'delinquency_90_count' AND data_type = 'INT64' THEN 'PASS'
    WHEN column_name = 'provision_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'ecl_amount' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'collateral_coverage' AND data_type = 'NUMERIC' THEN 'PASS'
    WHEN column_name = 'load_date' AND data_type = 'DATE' THEN 'PASS'
    WHEN column_name = 'load_timestamp' AND data_type = 'TIMESTAMP' THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_datamart.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'rpt_risk_exposure_summary'
ORDER BY ordinal_position;

-- =============================================================
-- CHECK 3: Key uniqueness (report_date + region + product + risk_rating)
-- =============================================================
SELECT
  'KEY_UNIQUENESS_CHECK' AS check_name,
  COUNT(*) AS duplicate_count,
  CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM (
  SELECT report_date, region_code, product_code, risk_rating_code, COUNT(*) AS cnt
  FROM `edw_datamart.rpt_risk_exposure_summary`
  WHERE report_date = v_report_date
  GROUP BY report_date, region_code, product_code, risk_rating_code
  HAVING COUNT(*) > 1
);

-- =============================================================
-- CHECK 4: Measure reconciliation (total_exposure_amount, provision_amount, ecl_amount)
-- =============================================================
SELECT
  'EXPOSURE_SUM_CHECK' AS check_name,
  source_sum,
  target_sum,
  ABS(source_sum - target_sum) AS difference,
  CASE
    WHEN source_sum = 0 AND target_sum = 0 THEN 'PASS'
    WHEN ABS(source_sum - target_sum) / GREATEST(ABS(source_sum), 1) < 0.0001 THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM (
  SELECT
    (SELECT IFNULL(SUM(outstanding_balance), 0)
     FROM `edw_core.fct_loan_portfolio_monthly`
     WHERE snapshot_date = v_report_date) AS source_sum,
    (SELECT IFNULL(SUM(total_exposure_amount), 0)
     FROM `edw_datamart.rpt_risk_exposure_summary`
     WHERE report_date = v_report_date) AS target_sum
);

SELECT
  'SECURED_UNSECURED_CHECK' AS check_name,
  total_exposure AS expected_amount,
  secured_plus_unsecured AS actual_amount,
  ABS(total_exposure - secured_plus_unsecured) AS difference,
  CASE
    WHEN ABS(total_exposure - secured_plus_unsecured) < 0.01 THEN 'PASS'
    ELSE 'FAIL'
  END AS result
FROM (
  SELECT
    IFNULL(SUM(total_exposure_amount), 0) AS total_exposure,
    IFNULL(SUM(secured_amount + unsecured_amount), 0) AS secured_plus_unsecured
  FROM `edw_datamart.rpt_risk_exposure_summary`
  WHERE report_date = v_report_date
);

-- =============================================================
-- CHECK 5: Null analysis on key columns
-- =============================================================
SELECT
  'NULL_CHECK' AS check_name,
  COUNTIF(total_exposure_amount IS NULL) AS null_total_exposure,
  COUNTIF(secured_amount IS NULL) AS null_secured,
  COUNTIF(unsecured_amount IS NULL) AS null_unsecured,
  COUNTIF(loan_count IS NULL) AS null_loan_count,
  COUNTIF(ecl_amount IS NULL) AS null_ecl,
  COUNT(*) AS total_rows,
  CASE
    WHEN COUNTIF(total_exposure_amount IS NULL) = 0
     AND COUNTIF(loan_count IS NULL) = 0
     AND COUNTIF(ecl_amount IS NULL) = 0
    THEN 'PASS'
    ELSE 'REVIEW'
  END AS result
FROM `edw_datamart.rpt_risk_exposure_summary`
WHERE report_date = v_report_date;
