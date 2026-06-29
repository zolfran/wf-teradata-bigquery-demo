-- BigQuery Script: load_account_balance
-- Converted from: legacy/bteq/load_acct_balance.bteq
-- Pattern: Truncate-and-reload (daily full replace for balance date)
-- Schedule: Daily at 04:00 UTC via Cloud Composer / Scheduled Query

DECLARE run_date DATE DEFAULT CURRENT_DATE();

BEGIN

  -- Step 1: Delete existing records for today's feed (idempotent reload)
  DELETE FROM `edw_staging.stg_account_balance`
  WHERE balance_date = run_date;

  -- Step 2: Insert from feed table (loaded by prior ingestion pipeline)
  INSERT INTO `edw_staging.stg_account_balance` (
    account_id,
    balance_date,
    ledger_balance,
    available_balance,
    hold_amount,
    account_status_code,
    source_system_code,
    load_date,
    load_timestamp
  )
  SELECT
    CAST(account_id AS INT64),
    CAST(balance_date AS DATE),
    CAST(ledger_balance AS NUMERIC),
    CAST(available_balance AS NUMERIC),
    IFNULL(CAST(hold_amount AS NUMERIC), 0),
    account_status_code,
    'CBS',  -- Core Banking System
    CURRENT_DATE(),
    CURRENT_TIMESTAMP()
  FROM `edw_staging.account_balance_feed`
  WHERE account_id IS NOT NULL
    AND balance_date IS NOT NULL;

EXCEPTION WHEN ERROR THEN
  SELECT @@error.message AS error_message;
  RAISE;
END;
