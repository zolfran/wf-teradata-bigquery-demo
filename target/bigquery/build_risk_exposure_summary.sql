-- BigQuery Script: build_risk_exposure_summary
-- Converted from: legacy/bteq/build_risk_exposure_summary.bteq
-- Pattern: Delete-and-reload (monthly full replace for report date)
-- Schedule: 2nd business day of each month at 10:00 UTC via Cloud Composer

DECLARE v_report_date DATE;
DECLARE v_previous_report_date DATE;
DECLARE v_loan_count INT64;

BEGIN

  -- Step 1: Determine reporting period from latest portfolio snapshot
  SET v_report_date = (
    SELECT MAX(snapshot_date)
    FROM `edw_core.fct_loan_portfolio_monthly`
  );

  SET v_previous_report_date = DATE_ADD(v_report_date, INTERVAL -1 MONTH);

  -- Validate: Ensure portfolio load has completed
  SET v_loan_count = (
    SELECT COUNT(*)
    FROM `edw_core.fct_loan_portfolio_monthly`
    WHERE snapshot_date = v_report_date
  );

  IF v_loan_count = 0 THEN
    RAISE USING MESSAGE = 'Portfolio load not complete: zero loans for report_date';
  END IF;

  -- Step 2: Build intermediate exposure detail with ECL and provision lookups
  CREATE TEMP TABLE tmp_exposure_detail AS
  SELECT
    lp.region_code,
    lp.product_code,
    lp.risk_rating_code,
    lp.loan_id,
    lp.outstanding_balance,
    lp.interest_rate,
    lp.collateral_amount,
    lp.ltv_ratio,
    lp.days_past_due,
    lp.delinquency_code,
    -- Determine secured vs unsecured portion
    CASE
      WHEN lp.collateral_amount >= lp.outstanding_balance THEN lp.outstanding_balance
      ELSE IFNULL(lp.collateral_amount, 0)
    END AS secured_portion,
    CASE
      WHEN lp.collateral_amount >= lp.outstanding_balance THEN 0
      ELSE lp.outstanding_balance - IFNULL(lp.collateral_amount, 0)
    END AS unsecured_portion,
    -- ECL model output
    COALESCE(ecl.pd_12m, 0) AS pd_12m,
    COALESCE(ecl.lgd, 0.45) AS lgd,
    COALESCE(ecl.ead, lp.outstanding_balance) AS ead,
    -- Provision lookup
    COALESCE(prov.provision_amount, 0) AS provision_amount
  FROM `edw_core.fct_loan_portfolio_monthly` AS lp
  LEFT JOIN `edw_staging.stg_ecl_model_output` AS ecl
    ON lp.loan_id = ecl.loan_id
    AND ecl.model_run_date = v_report_date
  LEFT JOIN `edw_staging.stg_provision` AS prov
    ON lp.loan_id = prov.loan_id
    AND prov.provision_date = v_report_date
  WHERE lp.snapshot_date = v_report_date;

  -- Step 3: Delete target for the reporting period (idempotent)
  DELETE FROM `edw_datamart.rpt_risk_exposure_summary`
  WHERE report_date = v_report_date;

  -- Step 4: Aggregate and insert into datamart
  INSERT INTO `edw_datamart.rpt_risk_exposure_summary` (
    report_date,
    region_code,
    product_code,
    risk_rating_code,
    total_exposure_amount,
    secured_amount,
    unsecured_amount,
    weighted_average_rate,
    weighted_average_ltv,
    loan_count,
    delinquency_30_count,
    delinquency_60_count,
    delinquency_90_count,
    provision_amount,
    ecl_amount,
    collateral_coverage,
    load_date,
    load_timestamp
  )
  SELECT
    v_report_date AS report_date,
    d.region_code,
    d.product_code,
    d.risk_rating_code,
    -- Exposure amounts
    SUM(d.outstanding_balance) AS total_exposure_amount,
    SUM(d.secured_portion) AS secured_amount,
    SUM(d.unsecured_portion) AS unsecured_amount,
    -- Weighted averages
    CASE
      WHEN SUM(d.outstanding_balance) > 0 THEN
        SUM(d.interest_rate * d.outstanding_balance) / SUM(d.outstanding_balance)
      ELSE 0.0000
    END AS weighted_average_rate,
    CASE
      WHEN SUM(d.outstanding_balance) > 0 THEN
        SUM(d.ltv_ratio * d.outstanding_balance) / SUM(d.outstanding_balance)
      ELSE 0.0000
    END AS weighted_average_ltv,
    -- Counts
    COUNT(*) AS loan_count,
    SUM(CASE WHEN d.delinquency_code = '30' THEN 1 ELSE 0 END) AS delinquency_30_count,
    SUM(CASE WHEN d.delinquency_code = '60' THEN 1 ELSE 0 END) AS delinquency_60_count,
    SUM(CASE WHEN d.delinquency_code = '90' THEN 1 ELSE 0 END) AS delinquency_90_count,
    -- Provisions and ECL
    SUM(d.provision_amount) AS provision_amount,
    SUM(d.pd_12m * d.lgd * d.ead) AS ecl_amount,
    -- Collateral coverage ratio
    CASE
      WHEN SUM(d.outstanding_balance) > 0 THEN
        SUM(d.collateral_amount) / SUM(d.outstanding_balance)
      ELSE 0.0000
    END AS collateral_coverage,
    -- Audit columns
    CURRENT_DATE() AS load_date,
    CURRENT_TIMESTAMP() AS load_timestamp
  FROM tmp_exposure_detail AS d
  GROUP BY d.region_code, d.product_code, d.risk_rating_code;

  -- Step 5: Clean up temp table
  DROP TABLE IF EXISTS tmp_exposure_detail;

EXCEPTION WHEN ERROR THEN
  SELECT @@error.message AS error_message;
  RAISE;
END;
