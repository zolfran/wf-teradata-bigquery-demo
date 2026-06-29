-- BigQuery DDL: edw_datamart.rpt_risk_exposure_summary
-- Converted from: EDW_DM.RISK_EXPOSURE_SUMMARY (Teradata)
-- Conversion date: 2024-03-15

CREATE TABLE IF NOT EXISTS `edw_datamart.rpt_risk_exposure_summary` (
  report_date              DATE          NOT NULL,
  region_code              STRING        NOT NULL,
  product_code             STRING        NOT NULL,
  risk_rating_code         STRING        NOT NULL,
  total_exposure_amount    NUMERIC(18,2),
  secured_amount           NUMERIC(18,2),
  unsecured_amount         NUMERIC(18,2),
  weighted_average_rate    NUMERIC(7,4),
  weighted_average_ltv     NUMERIC(7,4),
  loan_count               INT64,
  delinquency_30_count     INT64,
  delinquency_60_count     INT64,
  delinquency_90_count     INT64,
  provision_amount         NUMERIC(18,2),
  ecl_amount               NUMERIC(18,2),
  collateral_coverage      NUMERIC(7,4),
  load_date                DATE,
  load_timestamp           TIMESTAMP
)
PARTITION BY DATE_TRUNC(report_date, MONTH)
CLUSTER BY report_date, region_code, product_code, risk_rating_code
OPTIONS(
  description = 'Aggregated credit risk exposure by region, product, and risk rating for regulatory reporting.',
  labels = [('source_system', 'teradata'), ('migration_batch', 'batch_001')]
);
