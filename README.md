# Teradata → BigQuery Migration Demo

Synthetic demonstration repository for the Teradata-to-BigQuery data platform migration program.
Contains representative ETL jobs at varying complexity levels, house standards, and a golden reference example.

## Repository Structure

```
/legacy
  /ddl            # Teradata CREATE TABLE / DDL (synthetic schemas)
  /bteq           # BTEQ scripts and stored procedures
  /informatica    # Informatica PowerCenter mappings (XML exports)
/target
  /bigquery       # Converted BigQuery DDL + SQL (output lands here)
  /pyspark        # PySpark conversions (if applicable)
/standards
  naming_conventions.md    # Column, table, dataset naming rules
  conversion_rules.md      # Type mapping, SQL conversion, validation rules
/examples
  # One fully converted job (golden reference)
```

## Jobs Inventory

| Job | Source File | Difficulty | Description |
|-----|------------|------------|-------------|
| `load_acct_balance` | `legacy/bteq/load_acct_balance.bteq` | Easy | Daily balance staging reload |
| `load_acct_txns_daily` | `legacy/bteq/load_acct_txns_daily.bteq` | Easy | Daily transaction aggregation |
| `load_cust_dim_scd2` | `legacy/bteq/load_cust_dim_scd2.bteq` | Medium | SCD Type 2 customer dimension |
| `load_loan_portfolio_monthly` | `legacy/bteq/load_loan_portfolio_monthly.bteq` | Medium | Monthly loan portfolio snapshot |
| `load_daily_revenue_calc` | `legacy/bteq/load_daily_revenue_calc.bteq` | Medium | Daily revenue calculation |
| `build_risk_exposure_summary` | `legacy/bteq/build_risk_exposure_summary.bteq` | Hard | Credit risk exposure datamart |
| `load_payment_waterfall` | `legacy/bteq/load_payment_waterfall.bteq` | Hard | Payment allocation waterfall |
| `m_acct_txn_agg` | `legacy/informatica/m_acct_txn_agg.xml` | Easy | Informatica: txn aggregation |
| `m_customer_360_load` | `legacy/informatica/m_customer_360_load.xml` | Hard | Informatica: customer 360 view |

## How to Use

1. **Review standards** in `/standards` — these define the expected output format.
2. **Pick a job** from `/legacy` to convert.
3. **Run the Devin playbook** "Teradata to BigQuery: convert one ETL job" with the job path.
4. **Review output** in the PR against the golden example in `/examples`.

## Important Notes

- All data is **synthetic** — no production schemas, no real credentials.
- The `/target` directory starts empty; converted code is written here via PRs.
- Each conversion produces: DDL, transformation SQL, validation harness, and MIGRATION_NOTES.md.
