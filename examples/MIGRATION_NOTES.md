# Migration Notes: load_acct_balance → load_account_balance

## Summary

Converts the daily account balance staging load from Teradata BTEQ to BigQuery Standard SQL.
The job performs a truncate-and-reload for the current date's balance data from an upstream feed table.

## Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | Used `DELETE` + `INSERT` instead of `TRUNCATE` | BigQuery `TRUNCATE` removes all partitions; `DELETE WHERE balance_date = run_date` preserves history and is idempotent. |
| 2 | Mapped `ZEROIFNULL(HOLD_AMT)` → `IFNULL(hold_amount, 0)` | Equivalent semantics; `IFNULL` is idiomatic BigQuery. |
| 3 | Dropped `COLLECT STATISTICS` | BigQuery manages statistics automatically; no equivalent needed. |
| 4 | Added `BEGIN...EXCEPTION` block | Replaces BTEQ `.IF ERRORCODE` error handling with BigQuery scripting exception handling. |
| 5 | Partitioned by `MONTH` on `balance_date` | Source had no explicit partitioning; chose monthly per conversion_rules.md (<1 TB guidance). |
| 6 | Clustered by `account_id` | Mirrors the Teradata PRIMARY INDEX for query performance. |

## Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| Feed table schema may differ in BigQuery | Low | Validation harness CHECK 2 verifies schema. |
| `CAST(hold_amount AS NUMERIC)` may fail on non-numeric source data | Low | Source is typed in Teradata; defensive IFNULL handles NULLs. |

## Open Questions

1. **Feed table naming**: Is the BigQuery feed table named `account_balance_feed` or does it follow a different convention? (Assumed `account_balance_feed` based on naming_conventions.md.)
2. **Scheduling**: Should this be a BigQuery Scheduled Query or orchestrated via Cloud Composer? (Assumed Scheduled Query for simplicity.)

## Column Lineage

| Source (Teradata) | Target (BigQuery) | Transformation |
|---|---|---|
| `EDW_STG.ACCT_BALANCE_FEED.ACCT_ID` | `stg_account_balance.account_id` | `CAST(... AS INT64)` |
| `EDW_STG.ACCT_BALANCE_FEED.BAL_DT` | `stg_account_balance.balance_date` | `CAST(... AS DATE)` |
| `EDW_STG.ACCT_BALANCE_FEED.LEDGER_BAL` | `stg_account_balance.ledger_balance` | `CAST(... AS NUMERIC)` |
| `EDW_STG.ACCT_BALANCE_FEED.AVAIL_BAL` | `stg_account_balance.available_balance` | `CAST(... AS NUMERIC)` |
| `EDW_STG.ACCT_BALANCE_FEED.HOLD_AMT` | `stg_account_balance.hold_amount` | `IFNULL(CAST(... AS NUMERIC), 0)` |
| `EDW_STG.ACCT_BALANCE_FEED.ACCT_STATUS_CD` | `stg_account_balance.account_status_code` | Direct (STRING) |
| _(derived constant)_ | `stg_account_balance.source_system_code` | Hardcoded `'CBS'` |
| _(system function)_ | `stg_account_balance.load_date` | `CURRENT_DATE()` |
| _(system function)_ | `stg_account_balance.load_timestamp` | `CURRENT_TIMESTAMP()` |
