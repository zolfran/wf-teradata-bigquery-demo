# Migration Notes: load_cust_dim_scd2 (Teradata → BigQuery)

## Summary

Converts the daily SCD Type 2 customer dimension load from Teradata BTEQ to BigQuery Standard SQL.
The job detects changes in name, address, segment, and contact fields between staging and the current dimension, expires changed records, inserts new versions with updated attributes, and adds brand-new customers.

## Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | Used UPDATE + INSERT pattern instead of MERGE | SCD2 requires both expiring the old record (UPDATE) and inserting the new version (INSERT) for the same business key. MERGE cannot do both in one statement for the same matched row. |
| 2 | Converted `BYTEINT CURR_IND` (0/1) → `BOOL is_current` | Per type mapping: BYTEINT with only 0/1 values converts to BOOL. |
| 3 | Renamed `EFF_START_DT`/`EFF_END_DT` → `effective_from_date`/`effective_to_date` | Per conversion_rules.md Section 4 SCD Type 2 conventions. |
| 4 | Clustered by `customer_id, is_current` instead of `customer_sk` | Source PI on surrogate key gives no BigQuery benefit (unique values). Clustering on business key + current flag matches typical query patterns. |
| 5 | Partitioned by `effective_from_date` (MONTH) | No date partition in source; `effective_from_date` is the natural time dimension for SCD2 record versioning. |
| 6 | Surrogate key via `MAX(customer_sk) + ROW_NUMBER()` | Preserves source logic; BigQuery lacks sequences. Could be replaced with `GENERATE_UUID()` if INT64 keys aren't required. |
| 7 | Dropped `COLLECT STATISTICS` | BigQuery manages statistics automatically. |
| 8 | Changed `DATE` (Teradata current date) → `CURRENT_DATE()` | BigQuery function equivalent. |
| 9 | Changed `DATE - 1` → `DATE_ADD(CURRENT_DATE(), INTERVAL -1 DAY)` | BigQuery date arithmetic. |
| 10 | Replaced `.IF ERRORCODE` → `BEGIN...EXCEPTION WHEN ERROR THEN RAISE` | BigQuery scripting error handling. |

## Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| Surrogate key generation via MAX + ROW_NUMBER is not concurrency-safe | Medium | Single-threaded scheduled execution assumed; if parallelized, switch to UUID or a key management service. |
| Step 3 re-joins staging to expired records which could match historical expired records | Low | Join condition includes `effective_to_date = yesterday` to only match records expired in this run. |
| `NOT IN` subquery for new customers may be slow on large dimensions | Low | BigQuery optimizer handles this well; alternatively rewrite as `LEFT JOIN ... WHERE dim.customer_id IS NULL`. |
| SET table implicit dedup not replicated | Low | Source staging table assumed to have unique `customer_id`; validation CHECK 3 verifies no duplicate current records. |

## Open Questions

1. **Staging table name**: Is the BigQuery staging table named `edw_staging.stg_customer_master`? (Assumed based on naming conventions.)
2. **Surrogate key strategy**: Should `customer_sk` remain as `MAX + ROW_NUMBER` or switch to `GENERATE_UUID()` for BigQuery? (Preserved source pattern.)
3. **Change detection fields**: The source tracks changes on 8 fields. Should any additional fields trigger a new SCD2 version? (Preserved source behavior.)
4. **Initial load**: This script handles incremental SCD2. Is there a separate initial/full load process needed? (Not in scope of this conversion.)

## Column Lineage

| Source (Teradata) | Target (BigQuery) | Transformation |
|---|---|---|
| _(derived)_ `MAX(CUST_SK) + ROW_NUMBER()` | `dim_customer.customer_sk` | Surrogate key generation |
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
| _(system: CURRENT_DATE())_ | `dim_customer.effective_from_date` | Set to load date for new versions |
| _(constant: 9999-12-31)_ | `dim_customer.effective_to_date` | Open-ended for current records |
| _(derived: TRUE/FALSE)_ | `dim_customer.is_current` | TRUE for active version, FALSE when expired |
| _(system: CURRENT_DATE())_ | `dim_customer.load_date` | `CURRENT_DATE()` |
| _(system: CURRENT_TIMESTAMP())_ | `dim_customer.load_timestamp` | `CURRENT_TIMESTAMP()` |
