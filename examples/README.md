# Golden Reference Example

This folder contains a **fully converted** example of the `load_acct_balance` job
(difficulty: EASY) to demonstrate the expected output format, quality, and structure.

Use this as the reference when reviewing Devin's conversion output.

## Contents

| File | Purpose |
|------|---------|
| `bigquery_ddl/edw_staging__stg_account_balance.sql` | Converted BigQuery DDL |
| `bigquery_sql/load_account_balance.sql` | Converted transformation (BigQuery scripting) |
| `validation/validate_load_account_balance.sql` | Validation harness |
| `MIGRATION_NOTES.md` | Decisions, risks, lineage |
