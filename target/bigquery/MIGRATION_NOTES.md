# Migration Notes: load_acct_txns_daily → load_acct_txns_daily

## Summary

Converts the daily account transaction aggregation job from Teradata BTEQ to BigQuery Standard SQL.
The job deletes the prior day's summary rows (idempotent), then aggregates completed transactions from staging by account, date, and type — producing daily counts and amounts in the `fct_account_transactions_daily` fact table.

## Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | Used `DELETE` + `INSERT` instead of `MERGE` | Source pattern is a full-replace for a single date partition; DELETE + INSERT mirrors the original idempotent BTEQ logic and is simpler than MERGE for this case. |
| 2 | Mapped `DATE - 1` → `DATE_SUB(CURRENT_DATE(), INTERVAL 1 DAY)` | BigQuery does not support Teradata date arithmetic; `DATE_SUB` is the idiomatic equivalent. |
| 3 | Dropped `COLLECT STATISTICS` | BigQuery manages table statistics automatically; no equivalent needed. |
| 4 | Added `BEGIN...EXCEPTION` block | Replaces BTEQ `.IF ERRORCODE` error handling with BigQuery scripting exception handling. |
| 5 | Partitioned by `MONTH` on `transaction_date` | Original Teradata table used monthly RANGE_N partitioning; mapped per conversion_rules.md (< 1 TB → MONTH). |
| 6 | Clustered by `account_id` | Mirrors the Teradata PRIMARY INDEX for query performance on account-based lookups. |
| 7 | Source table name: `edw_staging.transaction_detail_staging` | Expanded `EDW_STG.TXN_DETAIL_STG` per naming_conventions.md (abbreviations expanded, dataset mapped). |
| 8 | `CHAR(3)` → `STRING` | BigQuery STRING is unbounded; length constraints are not enforced at the DDL level. |

## Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| Source table `transaction_detail_staging` column names may differ in BigQuery | Low | Validation harness CHECK 2 verifies schema; column mapping documented in lineage below. |
| Teradata `SET` table implicit dedup not replicated | Low | The `GROUP BY` in the INSERT already deduplicates by the natural key (account_id + transaction_date + transaction_type_code); no additional dedup needed. |
| `CURRENT_DATE()` behavior difference across timezones | Low | Both source and target schedule at a fixed UTC time (06:00); no timezone shift expected. |

## Open Questions

1. **Staging table naming**: Is the BigQuery staging table named `edw_staging.transaction_detail_staging` or does it follow a different convention? (Assumed expansion of `TXN_DETAIL_STG` per naming_conventions.md.)
2. **Scheduling**: Should this be a BigQuery Scheduled Query or orchestrated via Cloud Composer? (Assumed Scheduled Query; original ran daily at 06:00 UTC.)
3. **Transaction status filter**: The source filters on `TXN_STATUS_CD = 'C'` — confirm the staging table in BigQuery carries the same `transaction_status_code` column with value `'C'` for completed.

## Column Lineage

| Source (Teradata) | Target (BigQuery) | Transformation |
|---|---|---|
| `EDW_STG.TXN_DETAIL_STG.ACCT_ID` | `fct_account_transactions_daily.account_id` | `CAST(... AS INT64)` |
| `EDW_STG.TXN_DETAIL_STG.TXN_DT` | `fct_account_transactions_daily.transaction_date` | Direct (DATE) — group key |
| `EDW_STG.TXN_DETAIL_STG.TXN_TYPE_CD` | `fct_account_transactions_daily.transaction_type_code` | Direct (STRING) — group key |
| `COUNT(*)` | `fct_account_transactions_daily.transaction_count` | Aggregation: count of detail rows per group |
| `SUM(TXN_AMT)` | `fct_account_transactions_daily.transaction_amount` | Aggregation: sum of all transaction amounts |
| `SUM(CASE WHEN TXN_AMT < 0 ...)` | `fct_account_transactions_daily.debit_amount` | Aggregation: absolute value sum of negative amounts |
| `SUM(CASE WHEN TXN_AMT >= 0 ...)` | `fct_account_transactions_daily.credit_amount` | Aggregation: sum of non-negative amounts |
| `SUM(TXN_AMT)` | `fct_account_transactions_daily.net_amount` | Aggregation: same as transaction_amount (net = credits − debits) |
| _(system function)_ | `fct_account_transactions_daily.load_date` | `CURRENT_DATE()` |
| _(system function)_ | `fct_account_transactions_daily.load_timestamp` | `CURRENT_TIMESTAMP()` |
