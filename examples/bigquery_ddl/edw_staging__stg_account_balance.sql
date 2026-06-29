-- BigQuery DDL: edw_staging.stg_account_balance
-- Converted from: EDW_STG.ACCT_BALANCE_STG (Teradata)
-- Conversion date: 2024-03-15

CREATE TABLE IF NOT EXISTS `edw_staging.stg_account_balance` (
  account_id        INT64         NOT NULL,
  balance_date      DATE          NOT NULL,
  ledger_balance    NUMERIC(15,2),
  available_balance NUMERIC(15,2),
  hold_amount       NUMERIC(15,2),
  account_status_code STRING,
  source_system_code  STRING,
  load_date         DATE,
  load_timestamp    TIMESTAMP
)
PARTITION BY DATE_TRUNC(balance_date, MONTH)
CLUSTER BY account_id
OPTIONS(
  description = 'Staging table receiving daily balance snapshot from core banking.',
  labels = [('source_system', 'teradata'), ('migration_batch', 'batch_001')]
);
