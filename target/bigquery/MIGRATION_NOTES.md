# Migration Notes: build_risk_exposure_summary (Teradata → BigQuery)

## Summary

Converts the monthly credit risk exposure datamart build from Teradata BTEQ to BigQuery Standard SQL.
The job aggregates loan portfolio data by region, product, and risk rating, computing weighted-average metrics (interest rate, LTV), delinquency bucketing, ECL (Expected Credit Loss = PD × LGD × EAD), and collateral coverage ratios.
It joins loan portfolio, ECL model output, and provision staging tables, then loads aggregated results into the reporting layer using a delete-and-reload pattern.

## Decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | Replaced volatile tables (`VT_RPT_PARAMS`, `VT_EXPOSURE_DETAIL`) with `DECLARE` variables and `CREATE TEMP TABLE` | BigQuery scripting supports session-scoped temp tables and variables; no volatile table concept. |
| 2 | Mapped `ZEROIFNULL(x)` → `IFNULL(x, 0)` | Equivalent semantics; `IFNULL` is idiomatic BigQuery per `conversion_rules.md`. |
| 3 | Replaced `ADD_MONTHS(date, -1)` → `DATE_ADD(date, INTERVAL -1 MONTH)` | BigQuery date arithmetic per function mapping table. |
| 4 | Replaced BTEQ `.IF ERRORCODE` → `BEGIN...EXCEPTION WHEN ERROR THEN` | BigQuery scripting error handling; single exception block wraps all steps. |
| 5 | Replaced `.IF ACTIVITYCOUNT = 0 THEN .QUIT 8` → `IF v_loan_count = 0 THEN RAISE` | Explicit validation with descriptive error message. |
| 6 | Used `DELETE` + `INSERT` instead of `MERGE` | Source pattern is full-replace for a reporting period; delete-then-insert is clearer for full aggregation reload. |
| 7 | Dropped `COLLECT STATISTICS` | BigQuery manages statistics automatically; no equivalent needed. |
| 8 | Dropped `CREATE INDEX` on volatile table | BigQuery does not support user-created indexes; clustering on the target table serves the same purpose. |
| 9 | Partitioned by `MONTH` on `report_date` | Matches Teradata `RANGE_N ... EACH '1' MONTH`; per conversion rules, MONTH granularity for < 1 TB tables. |
| 10 | Clustered by `report_date, region_code, product_code, risk_rating_code` | Mirrors Teradata PRIMARY INDEX (4 columns, the maximum for BigQuery). |
| 11 | Used `COALESCE` for multi-value defaults (ECL fields), `IFNULL` for simple null-to-zero | Per constraints: `IFNULL` for single-value null replacement; `COALESCE` acceptable for multi-parameter defaults. |
| 12 | Prefixed script variables with `v_` | Avoids ambiguity between script variables and column names in DML statements. |
| 13 | `CHAR(n)` → `STRING` | BigQuery STRING is unbounded; per type mapping table. |

## Risks

| Risk | Severity | Mitigation |
|------|----------|------------|
| DECIMAL(7,4) → NUMERIC(7,4) precision difference in weighted averages | Low | NUMERIC has higher internal precision than Teradata DECIMAL; results should be at least as precise. |
| Default LGD of 0.45 when ECL model output is missing | Medium | Business assumption carried over from source; flag to risk team for confirmation. |
| `SET` table implicit dedup not replicated | Low | Source aggregation with `GROUP BY` on the business key already guarantees uniqueness; validation harness CHECK 3 verifies. |
| Variable/column name shadowing in BigQuery scripting | Low | Mitigated by prefixing all script variables with `v_`. |
| Source table naming assumptions (`fct_loan_portfolio_monthly`, `stg_ecl_model_output`, `stg_provision`) | Medium | Names derived from naming conventions; actual BigQuery table names need human confirmation. |

## Open Questions

1. **Source table names**: Are the BigQuery source tables named `edw_core.fct_loan_portfolio_monthly`, `edw_staging.stg_ecl_model_output`, and `edw_staging.stg_provision`? (Assumed based on `naming_conventions.md` mappings.)
2. **Default LGD value**: The source uses 0.45 as the default LGD when the ECL model has no output for a loan. Is this still the correct business assumption?
3. **CUST_DIM reference**: The BTEQ header references `EDW_CORE.CUST_DIM` as a source, but the script does not join to it. Was this planned but never implemented, or is the header outdated?
4. **Scheduling**: Should this be orchestrated via Cloud Composer (DAG) or BigQuery Scheduled Query? (Assumed Cloud Composer given multi-step dependency on `load_loan_portfolio_monthly`.)
5. **Partition expiration**: Should the target table have a partition expiration policy for regulatory retention? (Left unset pending business guidance.)

## Column Lineage

| Source (Teradata) | Target (BigQuery) | Transformation |
|---|---|---|
| _(derived)_ `MAX(SNAPSHOT_DT)` from `EDW_CORE.LOAN_PORTFOLIO_MONTHLY` | `rpt_risk_exposure_summary.report_date` | Script variable `v_report_date` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.REGION_CD` | `rpt_risk_exposure_summary.region_code` | GROUP BY dimension |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.PRODUCT_CD` | `rpt_risk_exposure_summary.product_code` | GROUP BY dimension |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.RISK_RATING_CD` | `rpt_risk_exposure_summary.risk_rating_code` | GROUP BY dimension |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.OUTSTANDING_BAL` | `rpt_risk_exposure_summary.total_exposure_amount` | `SUM(outstanding_balance)` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.COLLATERAL_AMT`, `.OUTSTANDING_BAL` | `rpt_risk_exposure_summary.secured_amount` | `SUM(CASE WHEN collateral >= balance THEN balance ELSE IFNULL(collateral, 0))` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.OUTSTANDING_BAL`, `.COLLATERAL_AMT` | `rpt_risk_exposure_summary.unsecured_amount` | `SUM(balance - IFNULL(collateral, 0))` when collateral < balance |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.INTEREST_RATE`, `.OUTSTANDING_BAL` | `rpt_risk_exposure_summary.weighted_average_rate` | `SUM(rate * balance) / SUM(balance)` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.LTV_RATIO`, `.OUTSTANDING_BAL` | `rpt_risk_exposure_summary.weighted_average_ltv` | `SUM(ltv * balance) / SUM(balance)` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.LOAN_ID` | `rpt_risk_exposure_summary.loan_count` | `COUNT(*)` per group |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.DELINQUENCY_CD` | `rpt_risk_exposure_summary.delinquency_30_count` | `SUM(CASE WHEN code = '30' THEN 1 ELSE 0 END)` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.DELINQUENCY_CD` | `rpt_risk_exposure_summary.delinquency_60_count` | `SUM(CASE WHEN code = '60' THEN 1 ELSE 0 END)` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.DELINQUENCY_CD` | `rpt_risk_exposure_summary.delinquency_90_count` | `SUM(CASE WHEN code = '90' THEN 1 ELSE 0 END)` |
| `EDW_STG.PROVISION_STG.PROVISION_AMT` | `rpt_risk_exposure_summary.provision_amount` | `SUM(COALESCE(provision_amount, 0))` |
| `EDW_STG.ECL_MODEL_OUTPUT.PD_12M`, `.LGD`, `.EAD` | `rpt_risk_exposure_summary.ecl_amount` | `SUM(pd_12m * lgd * ead)` |
| `EDW_CORE.LOAN_PORTFOLIO_MONTHLY.COLLATERAL_AMT`, `.OUTSTANDING_BAL` | `rpt_risk_exposure_summary.collateral_coverage` | `SUM(collateral) / SUM(balance)` |
| _(system function)_ | `rpt_risk_exposure_summary.load_date` | `CURRENT_DATE()` |
| _(system function)_ | `rpt_risk_exposure_summary.load_timestamp` | `CURRENT_TIMESTAMP()` |
