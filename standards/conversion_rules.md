# Conversion Rules — Teradata to BigQuery

## 1. Data Type Mapping

| Teradata Type | BigQuery Type | Notes |
|---|---|---|
| `INTEGER` / `INT` | `INT64` | |
| `SMALLINT` | `INT64` | No smaller int in BQ |
| `BIGINT` | `INT64` | |
| `DECIMAL(p,s)` / `NUMBER(p,s)` | `NUMERIC(p,s)` | Use `BIGNUMERIC` if p > 29 |
| `FLOAT` / `REAL` | `FLOAT64` | |
| `CHAR(n)` / `VARCHAR(n)` | `STRING` | BQ STRING is unbounded; drop length |
| `DATE` | `DATE` | |
| `TIMESTAMP` / `TIMESTAMP(0-6)` | `TIMESTAMP` | BQ always microsecond precision |
| `TIME` | `TIME` | |
| `BYTEINT` | `INT64` | Often used as boolean; convert to `BOOL` if values are only 0/1 |
| `BYTE` / `VARBYTE` | `BYTES` | |
| `CLOB` | `STRING` | |
| `BLOB` | `BYTES` | |
| `INTERVAL` | Not supported | Convert to INT64 (seconds/days) or STRING |
| `PERIOD(DATE)` / `PERIOD(TIMESTAMP)` | Two columns: `<col>_start`, `<col>_end` | |

## 2. DDL Conversion

### Primary Index → Clustering
- Teradata `PRIMARY INDEX (col1, col2)` → BigQuery `CLUSTER BY col1, col2` (max 4 columns).
- If PI has > 4 columns, pick the 4 most selective (highest cardinality first).

### Partitioning
- If Teradata table is partitioned by date (PARTITION BY RANGE_N), use BigQuery time-unit partitioning:
  ```sql
  PARTITION BY DATE_TRUNC(partition_column, DAY|MONTH|YEAR)
  ```
- Choose granularity based on data volume:
  - < 1 TB total → `MONTH`
  - 1–10 TB → `DAY`
  - > 10 TB → `DAY` with partition expiration if applicable.
- If no date partition exists but a date column is present, partition by the most common filter/join date column.

### Constraints
- Teradata `NOT NULL` → BigQuery `NOT NULL` (supported in DDL).
- Teradata `UNIQUE` / `PRIMARY KEY` → Drop from DDL (BigQuery doesn't enforce); document in column description.
- Teradata `CHECK` constraints → Implement as data quality assertions in the validation harness.
- Teradata `REFERENCES` (FK) → Drop; document lineage in MIGRATION_NOTES.md.

### Table Options
```sql
OPTIONS(
  description = '<original Teradata COMMENT or table purpose>',
  labels = [('source_system', 'teradata'), ('migration_batch', '<batch_id>')]
)
```

## 3. SQL Conversion

### Functions

| Teradata | BigQuery | Notes |
|---|---|---|
| `QUALIFY ROW_NUMBER() OVER(...)` | Same syntax supported | BQ has native QUALIFY |
| `SEL` | `SELECT` | |
| `SAMPLE n` | `TABLESAMPLE SYSTEM (percent)` or `ORDER BY RAND() LIMIT n` | |
| `.date` (current date) | `CURRENT_DATE()` | |
| `CAST(x AS FORMAT 'YYYY-MM-DD')` | `FORMAT_DATE('%Y-%m-%d', x)` | |
| `ZEROIFNULL(x)` | `IFNULL(x, 0)` | |
| `NULLIFZERO(x)` | `NULLIF(x, 0)` | |
| `TRIM(x)` | `TRIM(x)` | Same |
| `INDEX(str, substr)` | `STRPOS(str, substr)` | 1-based in both |
| `SUBSTR(str, start, len)` | `SUBSTR(str, start, len)` | Same |
| `ADD_MONTHS(date, n)` | `DATE_ADD(date, INTERVAL n MONTH)` | |
| `EXTRACT(YEAR FROM date)` | `EXTRACT(YEAR FROM date)` | Same |
| `COALESCE` | `COALESCE` | Same |
| `CASESPECIFIC` | N/A | BQ is always case-sensitive; remove |
| `CHARACTERS` / `CHARACTER_LENGTH` | `LENGTH(str)` | |
| `HASHROW(cols...)` | `FARM_FINGERPRINT(TO_JSON_STRING(STRUCT(cols...)))` | For hash-based dedup |
| `STRTOK(str, delim, n)` | `SPLIT(str, delim)[SAFE_ORDINAL(n)]` | |
| `OREPLACE(str, from, to)` | `REPLACE(str, from, to)` | |

### MERGE / UPSERT
- Teradata `MERGE INTO ... USING ... WHEN MATCHED THEN UPDATE WHEN NOT MATCHED THEN INSERT` → BigQuery `MERGE` (same ANSI syntax supported).
- Replace Teradata-specific `UPDATE ... FROM` (non-ANSI) with BigQuery `MERGE` or a `UPDATE ... FROM` using BigQuery syntax.

### Multistatement Scripts
- Teradata BTEQ `.IF ERRORCODE <> 0 THEN .QUIT 12` → BigQuery scripting:
  ```sql
  BEGIN
    -- statements
  EXCEPTION WHEN ERROR THEN
    SELECT @@error.message;
    RAISE;
  END;
  ```
- Replace `.LOGON`, `.LOGOFF`, `.RUN FILE` directives with equivalent orchestration (Airflow, Cloud Composer, or scheduled queries).

### Volatile / Temporary Tables
- `CREATE VOLATILE TABLE` → `CREATE TEMP TABLE` (session-scoped in BigQuery scripting) or materialize as a CTE if small.

### SET vs MULTISET
- Teradata `SET` tables (implicit dedup) → Add explicit `QUALIFY ROW_NUMBER() OVER (PARTITION BY <all_cols> ORDER BY 1) = 1` or a `DISTINCT` in the load query.

## 4. ETL / Informatica Conversion

- **Source Qualifier** → BigQuery `SELECT` from source table or view.
- **Expression Transformation** → Inline SQL expressions or BigQuery UDFs.
- **Filter Transformation** → `WHERE` clause.
- **Aggregator Transformation** → `GROUP BY` with aggregate functions.
- **Joiner Transformation** → `JOIN` (use explicit join type).
- **Lookup Transformation** → `LEFT JOIN` to lookup table (prefer `JOIN` over correlated subquery).
- **Router Transformation** → `CASE WHEN` with multiple insert targets, or separate queries per route.
- **Sequence Generator** → `ROW_NUMBER() OVER (ORDER BY ...)` or `GENERATE_UUID()` for surrogate keys.
- **Update Strategy** → `MERGE` statement with appropriate match conditions.
- **SCD Type 2** → Use `MERGE` with `WHEN MATCHED AND <change_detected> THEN UPDATE` + `WHEN NOT MATCHED THEN INSERT`. Add `effective_from_date`, `effective_to_date`, `is_current` columns.

## 5. Performance Best Practices

1. Avoid `SELECT *` — always enumerate columns explicitly.
2. Filter early: push `WHERE` predicates as close to source as possible.
3. Prefer `MERGE` over DELETE + INSERT for incremental loads.
4. Use `CLUSTER BY` on columns frequently used in `WHERE`, `JOIN`, and `GROUP BY`.
5. Materialize expensive CTEs as temp tables if referenced multiple times.
6. Avoid correlated subqueries — rewrite as `JOIN` or window functions.

## 6. Validation Requirements

Every converted job must include:
1. **Row count check**: source count vs target count (tolerance: 0 rows difference for full loads).
2. **Schema comparison**: column names, types, nullability match the converted DDL.
3. **Key uniqueness**: primary/business key columns have no duplicates in target.
4. **Measure reconciliation**: SUM of 2–3 key numeric columns matches between source and target (tolerance: 0.01% for floating point).
5. **Null analysis**: NULL counts on key columns do not increase vs source.

## 7. Documentation Requirements

Each converted job must have a `MIGRATION_NOTES.md` containing:
- **Summary**: 2–3 sentences on what the job does.
- **Decisions**: Any interpretation choices made during conversion.
- **Risks**: Potential issues (data type precision loss, behavioral differences).
- **Open Questions**: Items requiring human review.
- **Column Lineage**: Source column → Target column mapping table.
