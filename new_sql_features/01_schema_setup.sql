-- ============================================================
-- 01_schema_setup.sql
-- Oracle 26ai Feature-Demo: Schema & Seed-Daten
-- Ausführung: als DWH26AI_DEMO auf FREEPDB1
--
-- Beispiel (Docker):
--   docker cp sql/01_schema_setup.sql oracle-free:/tmp/
--   docker exec -i oracle-free bash -lc \
--     "/opt/oracle/product/26ai/dbhomeFree/bin/sqlplus -s dwh26ai_demo/demo_26ai@//localhost:1521/FREEPDB1 @/tmp/01_schema_setup.sql"
-- ============================================================

#CONN dwh26ai_demo/demo_26ai@localhost:1521/freepdb1;



#whenever SQLERROR EXIT SQL.SQLCODE

SET ECHO ON
SET FEEDBACK ON
SET LINESIZE 200
SET PAGESIZE 100
SET SERVEROUTPUT ON
SET DEFINE OFF

PROMPT ==========================================================
PROMPT 01: Schema & Seed-Daten (User: DWH26AI_DEMO)
PROMPT ==========================================================

SELECT sys_context('USERENV','CON_NAME') AS CON_NAME,
       sys_context('USERENV','CURRENT_USER') AS CURRENT_USER
-- ------------------------------------------------------------
FROM dual;
-- Cleanup bestehender Demo-Objekte (idempotenter Re-Run)
-- ------------------------------------------------------------
PROMPT
PROMPT -- Cleanup alte Demo-Objekte

BEGIN
  FOR R IN (
    SELECT mview_name AS NAME, 'MATERIALIZED VIEW' AS TYPE FROM user_mviews
    WHERE mview_name IN ('MV_SALES_SUMMARY')
  ) LOOP
    EXECUTE IMMEDIATE 'DROP MATERIALIZED VIEW ' || R.NAME;
  END LOOP;
END;
/

DROP VIEW  IF EXISTS v_sales_calendar;
DROP TABLE IF EXISTS dim_kunde;
DROP TABLE IF EXISTS src_sales_delta;
DROP TABLE IF EXISTS tgt_sales_delta;
DROP TABLE IF EXISTS fact_orders;
DROP TABLE IF EXISTS evt_processing;
DROP TABLE IF EXISTS dim_product_scd;
DROP TABLE IF EXISTS stg_employee;
DROP TABLE IF EXISTS fact_transpile;
DROP TABLE IF EXISTS fact_calendar_sales;
DROP TABLE IF EXISTS fact_mv_sales;
DROP TABLE IF EXISTS stg_load_demo;
-- Funktion aus Feature 8 ggf. entfernen
DROP TABLE IF EXISTS stg_load_old;
DROP TABLE IF EXISTS DEPT;
DROP TABLE IF EXISTS EMP;

BEGIN
  EXECUTE IMMEDIATE 'DROP FUNCTION f_norm_amount';
EXCEPTION WHEN OTHERS THEN
  -- ORA-04043: object does not exist
  IF SQLCODE != -4043 THEN RAISE; END IF;
END;
/

-- ------------------------------------------------------------
-- Feature 1: Schema Annotations
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle DIM_KUNDE (Feature 1 / auch Boolean-Nutzung)

CREATE TABLE dim_kunde (
  kdnr        NUMBER(10)    NOT NULL,
  kundename   VARCHAR2(100) NOT NULL,
  region      VARCHAR2(30),
  valid_from  DATE          NOT NULL,
  valid_to    DATE,
  is_current  BOOLEAN       DEFAULT TRUE,
  CONSTRAINT pk_dim_kunde PRIMARY KEY (kdnr, valid_from)
);

INSERT INTO dim_kunde VALUES (1001, 'Meyer GmbH',      'DACH', DATE '2024-01-01', DATE '2025-12-31', FALSE);
INSERT INTO dim_kunde VALUES (1001, 'Meyer GmbH',      'DACH', DATE '2026-01-01', NULL,              TRUE);
INSERT INTO dim_kunde VALUES (1002, 'Rossi S.p.A.',    'EU-S', DATE '2025-06-01', NULL,              TRUE);
INSERT INTO dim_kunde VALUES (1003, 'Nordic Data AB',  'EU-N', DATE '2023-03-15', NULL,              TRUE);
-- ------------------------------------------------------------
COMMIT;
-- Feature 2: Direct Joins for UPDATE/DELETE
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabellen SRC_SALES_DELTA / TGT_SALES_DELTA (Feature 2)

CREATE TABLE tgt_sales_delta (
  sale_id    NUMBER(10) PRIMARY KEY,
  amount     NUMBER(12,2),
  status     VARCHAR2(20),
  updated_at DATE
);

CREATE TABLE src_sales_delta (
  sale_id    NUMBER(10) PRIMARY KEY,
  amount     NUMBER(12,2),
  status     VARCHAR2(20)
);

INSERT INTO tgt_sales_delta VALUES (1, 100.00, 'OPEN',    DATE '2026-01-01');
INSERT INTO tgt_sales_delta VALUES (2, 200.00, 'OPEN',    DATE '2026-01-01');
INSERT INTO tgt_sales_delta VALUES (3, 300.00, 'OPEN',    DATE '2026-01-01');
INSERT INTO tgt_sales_delta VALUES (4, 400.00, 'OPEN',    DATE '2026-01-01');

-- Update

INSERT INTO src_sales_delta VALUES (2, 250.00, 'UPDATED');
-- Delete-Kandidat
INSERT INTO src_sales_delta VALUES (3, 300.00, 'DELETED');
-- kein Match in Target
INSERT INTO src_sales_delta VALUES (5, 500.00, 'NEW');
-- ------------------------------------------------------------
COMMIT;
-- Feature 4: Aggregation Filters
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle FACT_ORDERS (Feature 4)

CREATE TABLE fact_orders (
  order_id    NUMBER(10) PRIMARY KEY,
  customer_id NUMBER(10),
  order_date  DATE,
  amount      NUMBER(12,2),
  status      VARCHAR2(20)
);

INSERT INTO fact_orders VALUES (101, 1001, DATE '2026-01-10',  500.00, 'CLOSED');
INSERT INTO fact_orders VALUES (102, 1001, DATE '2026-01-15', 1500.00, 'CLOSED');
INSERT INTO fact_orders VALUES (103, 1002, DATE '2026-02-01',  200.00, 'OPEN');
INSERT INTO fact_orders VALUES (104, 1002, DATE '2026-02-10', 2200.00, 'CLOSED');
INSERT INTO fact_orders VALUES (105, 1003, DATE '2026-03-05',  800.00, 'CANCELLED');
INSERT INTO fact_orders VALUES (106, 1003, DATE '2026-03-20', 3000.00, 'CLOSED');
-- ------------------------------------------------------------
COMMIT;
-- Feature 5: Aggregation over INTERVAL
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle EVT_PROCESSING (Feature 5)

CREATE TABLE evt_processing (
  event_id     NUMBER(10) PRIMARY KEY,
  process_name VARCHAR2(50),
  DURATION     INTERVAL DAY(2) TO SECOND(0)
);

INSERT INTO evt_processing VALUES (1, 'LOAD_DIM',   INTERVAL '0 01:30:00' DAY TO SECOND);
INSERT INTO evt_processing VALUES (2, 'LOAD_FACT',  INTERVAL '0 02:45:00' DAY TO SECOND);
INSERT INTO evt_processing VALUES (3, 'VALIDATE',   INTERVAL '0 00:20:00' DAY TO SECOND);
INSERT INTO evt_processing VALUES (4, 'PUBLISH_MV', INTERVAL '0 00:35:00' DAY TO SECOND);
-- ------------------------------------------------------------
COMMIT;
-- Feature 6: BOOLEAN
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle DIM_PRODUCT_SCD (Feature 6)

CREATE TABLE dim_product_scd (
  product_id   NUMBER(10) PRIMARY KEY,
  product_name VARCHAR2(100),
  is_current   BOOLEAN DEFAULT TRUE,
  is_active    BOOLEAN DEFAULT TRUE
);

INSERT INTO dim_product_scd VALUES (10, 'Widget A', TRUE,  TRUE);
INSERT INTO dim_product_scd VALUES (11, 'Widget B', FALSE, TRUE);
INSERT INTO dim_product_scd VALUES (12, 'Widget C', TRUE,  FALSE);
-- ------------------------------------------------------------
COMMIT;
-- Feature 7: DEFAULT ON NULL
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle STG_EMPLOYEE (Feature 7)

CREATE TABLE stg_employee (
  emp_id   NUMBER(10) PRIMARY KEY,
  NAME     VARCHAR2(100) DEFAULT ON NULL 'UNKNOWN',
  status   VARCHAR2(20)  DEFAULT ON NULL 'NEW',
  load_ts  DATE          DEFAULT ON NULL sysdate
-- ------------------------------------------------------------
);
-- Feature 8: PL/SQL to SQL Transpiler
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle FACT_TRANSPILE + Funktion (Feature 8)

CREATE TABLE fact_transpile (
  ID     NUMBER(10) PRIMARY KEY,
  amount NUMBER(12,2),
  factor NUMBER(5,2)
);

INSERT INTO fact_transpile VALUES (1, 100, 1.19);
INSERT INTO fact_transpile VALUES (2, 200, 1.07);
INSERT INTO fact_transpile VALUES (3, 300, 1.00);
COMMIT;

CREATE OR REPLACE FUNCTION f_norm_amount(p_amount NUMBER, p_factor NUMBER)
RETURN NUMBER
DETERMINISTIC
IS
BEGIN
  -- einfache, transpiler-faehige PL/SQL-Logik
  IF p_amount IS NULL THEN
    RETURN 0;
  END IF;
  RETURN ROUND(p_amount * nvl(p_factor, 1), 2);
END;
/

-- ------------------------------------------------------------
-- Feature 9: Calendar Functions
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle FACT_CALENDAR_SALES (Feature 9)

CREATE TABLE fact_calendar_sales (
  sale_id   NUMBER(10) PRIMARY KEY,
  sale_date DATE NOT NULL,
  amount    NUMBER(12,2)
);

INSERT INTO fact_calendar_sales VALUES (1, DATE '2026-01-15', 100);
INSERT INTO fact_calendar_sales VALUES (2, DATE '2026-04-20', 200);
INSERT INTO fact_calendar_sales VALUES (3, DATE '2026-07-10', 300);
INSERT INTO fact_calendar_sales VALUES (4, DATE '2026-10-05', 400);
-- ------------------------------------------------------------
COMMIT;
-- Feature 10: Enhanced Materialized Views
-- ------------------------------------------------------------
PROMPT
PROMPT -- Tabelle FACT_MV_SALES (Feature 10)

CREATE TABLE fact_mv_sales (
  sale_id     NUMBER(10) PRIMARY KEY,
  dept_id     NUMBER(10),
  sale_date   DATE,
  sale_amount NUMBER(12,2)
);

INSERT INTO fact_mv_sales VALUES (1, 10, DATE '2026-01-10', 1000);
INSERT INTO fact_mv_sales VALUES (2, 10, DATE '2026-01-20', 1500);
INSERT INTO fact_mv_sales VALUES (3, 20, DATE '2026-02-05',  700);
INSERT INTO fact_mv_sales VALUES (4, 20, DATE '2026-02-25',  900);
INSERT INTO fact_mv_sales VALUES (5, 30, DATE '2026-03-01', 2000);
COMMIT;

PROMPT
PROMPT -- Objekt-Uebersicht
SELECT object_type, object_name, status
FROM user_objects
WHERE object_type IN ('TABLE','FUNCTION','MATERIALIZED VIEW')
ORDER BY object_type, object_name;

PROMPT ==========================================================
PROMPT 01: Schema & Seed-Daten fertig.
PROMPT     Naechster Schritt: 02_demo_10_features.sql
PROMPT ==========================================================
