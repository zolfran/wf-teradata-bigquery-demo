# Migration Notes: load_cust_dim_scd2 → load_cust_dim_scd2

## Summary

Converts the daily SCD Type 2 customer dimension load from Teradata BTEQ to BigQuery Standard SQL.
The job detects changes in customer name, address, segment, and contact fields against the current dimension,
expires old records, and inserts new versioned rows — maintaining full change history with effective dating.

## Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | Used multi-step approach (TEMP TABLE + UPDATE + INSERT) instead of single MERGE | BigQuery MERGE cannot simultaneously UPDATE an existing row and INSERT a new version of the same row; SCD2 requires both operations for changed records. |
| 2 | Converted `BYTEINT CURR_IND` (0/1) → `BOOL is_current` | Per conversion_rules.md: BYTEINT with only 0/1 values converts to BOOL. |
| 3 | Replaced `COALESCE(x, '')` → `IFNULL(x, '')` in change detection | `IFNULL` is the idiomatic BigQuery function for single-value null replacement per project standards. |
| 4 | Partitioned by `effective_start_date` (MONTH) | No explicit partition in Teradata source; chose the most common filter column for SCD2 queries. Monthly granularity per <1 TB guidance. |
| 5 | Clustered by `customer_id, is_current` | Mirrors Teradata PRIMARY INDEX on surrogate key but uses business key + current flag for typical query patterns (lookup by customer_id WHERE is_current = TRUE). |
| 6 | Dropped `COLLECT STATISTICS` | BigQuery manages statistics automatically; no equivalent needed. |
| 7 | Added `BEGIN...EXCEPTION` block | Replaces BTEQ `.IF ERRORCODE` error handling with BigQuery scripting exception handling. |
| 8 | Separated surrogate key assignment into two passes | Original BTEQ re-queries MAX(CUST_SK) before Step 4; BigQuery requires explicit SET to avoid key collisions between changed and new customer inserts. |
| 9 | Replaced `CREATE VOLATILE TABLE` → `CREATE TEMP TABLE` | Per conversion_rules.md: volatile tables become session-scoped temp tables in BigQuery scripting. |
| 10 | Expanded all abbreviations in column/table names | Per naming_conventions.md: CUST→customer, NM→name, CD→code, ADDR→address, NUM→number, DT→date, TS→timestamp. |

## Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| Surrogate key collision under concurrent execution | Medium | BigQuery scripting is single-threaded per session; add a mutex or use GENERATE_UUID() if parallel execution is required in future. |
| `NOT IN` subquery for new customer detection may be slow on large dimensions | Low | Can be rewritten as `LEFT JOIN ... WHERE dim.customer_id IS NULL` if performance is an issue. Consider replacing with NOT EXISTS. |
| BOOL semantics differ from BYTEINT | Low | All downstream consumers must use `TRUE/FALSE` instead of `1/0`. Validation harness checks is_current integrity. |
| Change detection uses string comparison with IFNULL empty-string coercion | Low | Preserves original Teradata behavior. NULL→'' conversion means NULL-to-NULL is not detected as a change (same as source). |

## Open Questions

1. **Staging table naming**: Is the BigQuery staging table named `edw_staging.stg_customer_master` or does it follow a different convention? (Assumed `stg_customer_master` based on naming_conventions.md.)
2. **Surrogate key strategy**: Should the surrogate key continue to use MAX+ROW_NUMBER, or should it migrate to `GENERATE_UUID()` / a sequence table? (Preserved original behavior.)
3. **Scheduling**: Should this be a BigQuery Scheduled Query or orchestrated via Cloud Composer? (Assumed Scheduled Query for simplicity.)
4. **Historical backfill**: Does the initial load of existing dimension data need a separate migration script? (Out of scope for this conversion.)

## Column Lineage

| Source (Teradata) | Target (BigQuery) | Transformation |
|---|---|---|
| `EDW_CORE.CUST_DIM.CUST_SK` | `dim_customer.customer_sk` | `MAX(customer_sk) + ROW_NUMBER()` (generated surrogate key) |
| `EDW_STG.CUST_MASTER_STG.CUST_ID` | `dim_customer.customer_id` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.CUST_NM` | `dim_customer.customer_name` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.CUST_FIRST_NM` | `dim_customer.customer_first_name` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.CUST_LAST_NM` | `dim_customer.customer_last_name` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.CUST_TYPE_CD` | `dim_customer.customer_type_code` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.CUST_SEGMENT` | `dim_customer.customer_segment` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.ADDR_LINE_1` | `dim_customer.address_line_1` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.ADDR_LINE_2` | `dim_customer.address_line_2` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.CITY_NM` | `dim_customer.city_name` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.STATE_CD` | `dim_customer.state_code` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.ZIP_CD` | `dim_customer.zip_code` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.COUNTRY_CD` | `dim_customer.country_code` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.PHONE_NUM` | `dim_customer.phone_number` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.EMAIL_ADDR` | `dim_customer.email_address` | Direct (STRING) |
| `EDW_STG.CUST_MASTER_STG.ACCT_OPEN_DT` | `dim_customer.account_open_date` | Direct (DATE) |
| `EDW_STG.CUST_MASTER_STG.CUST_SINCE_DT` | `dim_customer.customer_since_date` | Direct (DATE) |
| _(derived: CURRENT_DATE)_ | `dim_customer.effective_start_date` | `run_date` (CURRENT_DATE at execution) |
| _(derived: constant)_ | `dim_customer.effective_end_date` | `DATE '9999-12-31'` for current; `run_date - 1` for expired |
| _(derived: literal)_ | `dim_customer.is_current` | `TRUE` for new/updated; `FALSE` for expired |
| _(system function)_ | `dim_customer.load_date` | `CURRENT_DATE()` |
| _(system function)_ | `dim_customer.load_timestamp` | `CURRENT_TIMESTAMP()` |
