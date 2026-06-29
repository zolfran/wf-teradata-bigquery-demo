# Naming Conventions — Teradata to BigQuery Migration

## Dataset (Schema) Naming

| Teradata Database | BigQuery Dataset | Notes |
|---|---|---|
| `EDW_STG` | `edw_staging` | Spell out abbreviations |
| `EDW_CORE` | `edw_core` | |
| `EDW_DM` | `edw_datamart` | |
| `EDW_WORK` | `edw_work` | Temporary / intermediate tables |

- All BigQuery dataset names: **lowercase**, **snake_case**, no abbreviations beyond the above mapping.

## Table Naming

- Prefix tables with a layer indicator:
  - `stg_` — staging / raw ingestion
  - `int_` — intermediate transforms
  - `fct_` — fact tables
  - `dim_` — dimension tables
  - `rpt_` — reporting / aggregation tables
- Example: Teradata `EDW_CORE.ACCT_TXNS_DAILY` → BigQuery `edw_core.fct_account_transactions_daily`
- No abbreviations in table names. Expand: `ACCT` → `account`, `TXNS` → `transactions`, `CUST` → `customer`, `BAL` → `balance`, `DT` → `date`, `AMT` → `amount`, `NUM` → `number`, `DESC` → `description`.

## Column Naming

- All columns: **lowercase**, **snake_case**.
- Teradata `ACCT_ID` → BigQuery `account_id`.
- Surrogate keys: `<table>_sk` (e.g., `customer_sk`).
- Date/time columns: suffix `_date`, `_timestamp`, `_at` (for event times).
- Boolean columns: prefix `is_` or `has_`.
- Amount/measure columns: suffix `_amount`, `_count`, `_rate`, `_percent`.

## Stored Procedure / Script Naming

- BigQuery scripted routines: `sp_<domain>_<action>` (e.g., `sp_accounts_daily_aggregate`).
- Scheduled queries: `sq_<domain>_<action>`.

## File Naming in Repository

- DDL files: `<dataset>__<table_name>.sql` (double underscore separates dataset from table).
- Transformation scripts: `<job_name>.sql` matching the original BTEQ script name (lowercased).
- PySpark jobs: `<job_name>.py`.
- Validation harnesses: `validate_<job_name>.sql`.

## General Rules

1. Never use reserved words as identifiers; if unavoidable, backtick-quote them.
2. Maximum identifier length: 128 characters (BigQuery limit).
3. No Hungarian notation, no type prefixes on columns.
4. Consistent pluralization: table names are plural (`transactions`, not `transaction`), columns are singular.
