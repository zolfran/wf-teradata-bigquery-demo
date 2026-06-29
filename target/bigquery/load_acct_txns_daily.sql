-- BigQuery Script: load_acct_txns_daily
-- Converted from: legacy/bteq/load_acct_txns_daily.bteq
-- Pattern: Delete-and-insert (daily incremental aggregation)
-- Schedule: Daily at 06:00 UTC via Cloud Composer / Scheduled Query

DECLARE run_date DATE DEFAULT DATE_SUB(CURRENT_DATE(), INTERVAL 1 DAY);

BEGIN

  -- Step 1: Delete existing records for run_date (idempotent reload)
  DELETE FROM `edw_core.fct_account_transactions_daily`
  WHERE transaction_date = run_date;

  -- Step 2: Aggregate staging transactions and insert
  INSERT INTO `edw_core.fct_account_transactions_daily` (
    account_id,
    transaction_date,
    transaction_type_code,
    transaction_count,
    transaction_amount,
    debit_amount,
    credit_amount,
    net_amount,
    load_date,
    load_timestamp
  )
  SELECT
    CAST(s.account_id AS INT64),
    s.transaction_date,
    s.transaction_type_code,
    COUNT(*) AS transaction_count,
    SUM(s.transaction_amount) AS transaction_amount,
    SUM(CASE WHEN s.transaction_amount < 0 THEN ABS(s.transaction_amount) ELSE 0 END) AS debit_amount,
    SUM(CASE WHEN s.transaction_amount >= 0 THEN s.transaction_amount ELSE 0 END) AS credit_amount,
    SUM(s.transaction_amount) AS net_amount,
    CURRENT_DATE() AS load_date,
    CURRENT_TIMESTAMP() AS load_timestamp
  FROM `edw_staging.transaction_detail_staging` s
  WHERE s.transaction_date = run_date
    AND s.transaction_status_code = 'C'
  GROUP BY
    s.account_id,
    s.transaction_date,
    s.transaction_type_code;

EXCEPTION WHEN ERROR THEN
  SELECT @@error.message AS error_message;
  RAISE;
END;
