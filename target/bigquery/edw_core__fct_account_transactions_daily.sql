-- BigQuery DDL: edw_core.fct_account_transactions_daily
-- Converted from: EDW_CORE.ACCT_TXNS_DAILY (Teradata)
-- Conversion date: 2026-06-29

CREATE TABLE IF NOT EXISTS `edw_core.fct_account_transactions_daily` (
  account_id            INT64         NOT NULL,
  transaction_date      DATE          NOT NULL,
  transaction_type_code STRING,
  transaction_count     INT64,
  transaction_amount    NUMERIC(15,2),
  debit_amount          NUMERIC(15,2),
  credit_amount         NUMERIC(15,2),
  net_amount            NUMERIC(15,2),
  load_date             DATE,
  load_timestamp        TIMESTAMP
)
PARTITION BY DATE_TRUNC(transaction_date, MONTH)
CLUSTER BY account_id
OPTIONS(
  description = 'Daily aggregated transaction counts and amounts per account.',
  labels = [('source_system', 'teradata'), ('migration_batch', 'batch_001')]
);
