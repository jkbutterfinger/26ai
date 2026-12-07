-- ============================================================
-- 02_demo_10_features.sql
-- Oracle 26ai Feature-Demo: 10 Features (je ein Beispiel)
-- Ausführung: als DWH26AI_DEMO auf FREEPDB1
--
-- Voraussetzung: 00_sys_create_user.sql und 01_schema_setup.sql
-- wurden erfolgreich ausgeführt.
--
-- Beispiel (Docker):
--   docker cp sql/02_demo_10_features.sql oracle-free:/tmp/
--   docker exec -i oracle-free bash -lc \
--     "/opt/oracle/product/26ai/dbhomeFree/bin/sqlplus -s dwh26ai_demo/demo_26ai@//localhost:1521/FREEPDB1 @/tmp/02_demo_10_features.sql"
-- ============================================================

#WHENEVER SQLERROR EXIT SQL.SQLCODE

SET ECHO ON
SET FEEDBACK ON
SET LINESIZE 80
SET PAGESIZE 100
SET SERVEROUTPUT ON
SET DEFINE OFF
SET TIMING OFF

PROMPT ##########################################################
PROMPT # ORACLE 26ai FEATURE DEMO - 10 FEATURES
PROMPT # User: DWH26AI_DEMO / DB: FREEPDB1
PROMPT ##########################################################

SELECT sys_context('USERENV','CON_NAME')      AS con_name,
       sys_context('USERENV','CURRENT_USER')  AS current_user,
       sys_context('USERENV','DB_NAME')       AS db_name
FROM dual;

pause;

SELECT banner_full FROM v$version WHERE ROWNUM = 1;

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 1: Schema Annotations
PROMPT Ziel: Benannte, maschinenlesbare Metadaten statt nur COMMENT
PROMPT ==========================================================

-- ALT (bis 19c): ein Freitext-Kommentar pro Objekt
COMMENT ON TABLE dim_kunde IS 'Kundenstamm, SCD2, Stand 2026';
COMMENT ON COLUMN dim_kunde.kdnr IS 'Kundennummer, kein PII';

PROMPT -- ALT: Kommentare sichtbar in USER_TAB_COMMENTS / USER_COL_COMMENTS
SELECT table_name, comments
FROM user_tab_comments
WHERE table_name = 'DIM_KUNDE';

SELECT column_name, comments
FROM user_col_comments
WHERE table_name = 'DIM_KUNDE'
  AND comments IS NOT NULL
ORDER BY column_name;

-- NEU (23ai/26ai): benannte Annotationen (Key-Value), mehrere pro Objekt
ALTER TABLE dim_kunde ANNOTATIONS (
  ADD Description 'Kundenstamm, SCD2',
  ADD Owner       'DWH-Core',
  ADD Grain       'kdnr, valid_from'
);

ALTER TABLE dim_kunde MODIFY (
  kdnr ANNOTATIONS (
    ADD PII          'N',
    ADD Business_Key 'Y'
  )
);

ALTER TABLE dim_kunde MODIFY (
  kundename ANNOTATIONS (
    ADD PII 'Y',
    ADD Masking 'HASH'
  )
);

PROMPT -- NEU: Annotationen maschinenlesbar abfragen
SELECT object_name, object_type, column_name, annotation_name, annotation_value
FROM user_annotations_usage
WHERE object_name = 'DIM_KUNDE'
ORDER BY column_name NULLS FIRST, annotation_name;

PROMPT -- Nachweis: Kommentare und Annotationen koexistieren
SELECT 'COMMENT' AS quelle, table_name AS object_name, comments AS wert
FROM user_tab_comments
WHERE table_name = 'DIM_KUNDE'
UNION ALL
SELECT 'ANNOTATION' AS quelle, object_name, annotation_name || '=' || annotation_value AS wert
FROM user_annotations_usage
WHERE object_name = 'DIM_KUNDE' AND column_name IS NULL
ORDER BY 1, 2;

pause;



PROMPT
PROMPT ==========================================================
PROMPT FEATURE 2: Direct Joins fuer UPDATE/DELETE
PROMPT Ziel: DML mit FROM/JOIN statt korrelierter Subquery
PROMPT ==========================================================

PROMPT -- Ausgangsdaten (Target)
SELECT sale_id, amount, status, TO_CHAR(updated_at,'YYYY-MM-DD') AS updated_at
FROM tgt_sales_delta
ORDER BY sale_id;

PROMPT -- Delta-Daten (Source)
SELECT sale_id, amount, status
FROM src_sales_delta
ORDER BY sale_id;

pause;


PROMPT -- ALT (Kommentar): korrelierte Subquery
PROMPT -- UPDATE tgt t
PROMPT --    SET t.amount = (SELECT s.amount FROM src s WHERE s.id = t.id)
PROMPT --  WHERE EXISTS (SELECT 1 FROM src s WHERE s.id = t.id);

PROMPT -- NEU (26ai): Direct Join im UPDATE
UPDATE tgt_sales_delta t
   SET t.amount     = s.amount,
       t.status     = s.status,
       t.updated_at = DATE '2026-12-06'
  FROM src_sales_delta s
 WHERE t.sale_id = s.sale_id;

PROMPT -- Ergebnis nach UPDATE
SELECT sale_id, amount, status, TO_CHAR(updated_at,'YYYY-MM-DD') AS updated_at
FROM tgt_sales_delta
ORDER BY sale_id;

PROMPT -- NEU (26ai): Direct Join im DELETE
DELETE FROM tgt_sales_delta t
  FROM src_sales_delta s
 WHERE t.sale_id = s.sale_id
   AND s.status = 'DELETED';

PROMPT -- Ergebnis nach DELETE (sale_id 3 wurde geloescht)
SELECT sale_id, amount, status, TO_CHAR(updated_at,'YYYY-MM-DD') AS updated_at
FROM tgt_sales_delta
ORDER BY sale_id;

ROLLBACK;

pause;

PROMPT -- ROLLBACK ausgefuehrt (Demo-Daten fuer Wiederholbarkeit zurueckgesetzt)

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 3: IF [NOT] EXISTS Syntax
PROMPT Ziel: Idempotente DDL-Skripte ohne PL/SQL-Exception-Handling
PROMPT ==========================================================

PROMPT -- ALT (Kommentar): klassischer PL/SQL-Block
PROMPT -- BEGIN
PROMPT --   EXECUTE IMMEDIATE 'CREATE TABLE stg_load (id NUMBER)';
PROMPT -- EXCEPTION WHEN OTHERS THEN
PROMPT --   IF SQLCODE != -955 THEN RAISE; END IF;
PROMPT -- END;
PROMPT -- /

PROMPT -- NEU (26ai): deklarativ, wiederholbar
DROP TABLE IF EXISTS stg_load_demo;
CREATE TABLE IF NOT EXISTS stg_load_demo (
  id        NUMBER(10),
  payload   VARCHAR2(100),
  load_ts   DATE DEFAULT SYSDATE
);

PROMPT -- Zweiter Aufruf: kein Fehler (idempotent)
CREATE TABLE IF NOT EXISTS stg_load_demo (
  id        NUMBER(10),
  payload   VARCHAR2(100),
  load_ts   DATE DEFAULT SYSDATE
);

PROMPT -- Nachweis: Tabelle existiert
SELECT table_name FROM user_tables WHERE table_name = 'STG_LOAD_DEMO';

PROMPT -- Hinweis: IF NOT EXISTS prueft nur Existenz, NICHT Struktur.
PROMPT -- Demo: abweichende Definition wird still akzeptiert (kein Fehler, keine Aenderung)
CREATE TABLE IF NOT EXISTS stg_load_demo (
  ganz_andere_spalte VARCHAR2(1)
);

PROMPT -- Struktur ist unveraendert (alte Definition bleibt)
DESC stg_load_demo

PROMPT -- DROP IF EXISTS: ebenfalls idempotent
DROP TABLE IF EXISTS stg_load_demo;
DROP TABLE IF EXISTS stg_load_demo;

PROMPT -- Nachweis: Tabelle entfernt
SELECT table_name FROM user_tables WHERE table_name = 'STG_LOAD_DEMO';

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 4: Aggregation Filters
PROMPT Ziel: Bedingte Aggregation lesbar mit FILTER (WHERE ...)
PROMPT ==========================================================

PROMPT -- Ausgangsdaten
SELECT order_id, customer_id, amount, status FROM fact_orders ORDER BY order_id;

PROMPT -- ALT: CASE im Aggregat
SELECT
  COUNT(*)                                              AS cnt_all,
  COUNT(CASE WHEN amount > 1000 THEN 1 END)             AS cnt_big_old,
  SUM(CASE WHEN status = 'CLOSED' THEN amount ELSE 0 END) AS sum_closed_old
FROM fact_orders;

PROMPT -- NEU (26ai): FILTER-Klausel
SELECT
  COUNT(*)                                              AS cnt_all,
  COUNT(*) FILTER (WHERE amount > 1000)                 AS cnt_big_new,
  SUM(amount) FILTER (WHERE status = 'CLOSED')          AS sum_closed_new
FROM fact_orders;

PROMPT -- Kombiniert: mehrere gefilterte Metriken in einer Abfrage (DWH-typisch)
SELECT
  customer_id,
  COUNT(*) FILTER (WHERE status = 'CLOSED')             AS closed_orders,
  COUNT(*) FILTER (WHERE status = 'CANCELLED')          AS cancelled_orders,
  SUM(amount) FILTER (WHERE amount > 1000)              AS sum_big_orders
FROM fact_orders
GROUP BY customer_id
ORDER BY customer_id;

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 5: Mit GROUP BY ALL
PROMPT Ziel: Keine Wiederholung von komplexen Funktionen mehr notwendig
PROMPT ==========================================================

desc evt_processing;

PROMPT -- Ausgangsdaten
SELECT event_id, process_name, duration FROM evt_processing ORDER BY event_id;

PROMPT -- ALT (Kommentar): Umweg ueber Sekunden/NUMERIC
PROMPT -- SELECT NUMTODSINTERVAL(SUM(EXTRACT(DAY FROM duration)*86400 + ...), 'SECOND') ...

PROMPT -- Mit GROUP BY ALL:

SELECT d.dname,
       e.job,
       EXTRACT(YEAR FROM e.hiredate) AS einstelljahr,
       COUNT(*)                       AS anzahl,
       ROUND(AVG(e.sal), 2)           AS avg_sal,
       SUM(NVL(e.comm, 0))            AS sum_comm
FROM   scott.emp  e
JOIN   scott.dept d ON d.deptno = e.deptno
WHERE  e.sal > 1000
GROUP  BY ALL
HAVING COUNT(*) >= 1
ORDER  BY d.dname, einstelljahr, e.job;
GROUP BY ALL gruppiert automatisch über d.dname, e.job und EXTRACT(YEAR FROM e.hiredate) – also alle nicht-aggregierten Select-Ausdrücke.


PROMPT -- Vor 23ai/26ai musste man alles explizit (inkl. Ausdruck wiederholen):
SELECT d.dname,
       e.job,
       EXTRACT(YEAR FROM e.hiredate) AS einstelljahr,
       COUNT(*)                       AS anzahl,
       ROUND(AVG(e.sal), 2)           AS avg_sal,
       SUM(NVL(e.comm, 0))            AS sum_comm
FROM   scott.emp  e
JOIN   scott.dept d ON d.deptno = e.deptno
WHERE  e.sal > 1000
GROUP  BY d.dname,
          e.job,
          EXTRACT(YEAR FROM e.hiredate)   -- Ausdruck musste wiederholt werden
HAVING COUNT(*) >= 1
ORDER  BY d.dname, einstelljahr, e.job;

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 6: BOOLEAN Datentyp
PROMPT Ziel: Echter BOOLEAN in Tabellen (kein CHAR(1)/NUMBER(1)-Mapping)
PROMPT ==========================================================

PROMPT -- ALT (Kommentar): CHAR(1) + CHECK-Constraint
PROMPT -- is_current CHAR(1) DEFAULT 'Y' CHECK (is_current IN ('Y','N'))

PROMPT -- NEU (26ai): nativer BOOLEAN
DESC dim_product_scd

PROMPT -- Daten einfuegen/lesen
SELECT product_id, product_name, is_current, is_active
FROM dim_product_scd
ORDER BY product_id;

PROMPT -- Boolesche Filter (lesbar, kein Y/N-Mapping)
SELECT product_id, product_name
FROM dim_product_scd
WHERE is_current AND is_active
ORDER BY product_id;

SELECT product_id, product_name, is_current, is_active
FROM dim_product_scd
WHERE NOT is_current OR NOT is_active
ORDER BY product_id;

PROMPT -- DML mit BOOLEAN-Literalen
INSERT INTO dim_product_scd VALUES (13, 'Widget D', FALSE, TRUE);
UPDATE dim_product_scd SET is_current = TRUE WHERE product_id = 11;
COMMIT;
INSERT INTO dim_product_scd VALUES (14, 'Widget XX', 'Y', 'N');

desc dim_product_scd

SELECT product_id, product_name, is_current, is_active
FROM dim_product_scd
ORDER BY product_id;

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 7: DEFAULT ON NULL
PROMPT Ziel: Default-Wert wird bei explizitem NULL automatisch gesetzt
PROMPT ==========================================================

PROMPT -- ALT (Kommentar): manuelle NVL/COALESCE-Logik in ETL/UPDATE
PROMPT -- UPDATE stg_employee SET name = NVL(name, 'UNKNOWN');

PROMPT -- NEU: Spaltendefinition mit DEFAULT ON NULL
DESC stg_employee

PROMPT -- INSERT: explizites NULL -> Default wird angewendet
INSERT INTO stg_employee (emp_id, name, status, load_ts)
VALUES (1, NULL, NULL, NULL);

PROMPT -- INSERT: Spalten weggelassen -> Default wird ebenfalls angewendet
INSERT INTO stg_employee (emp_id)
VALUES (2);

PROMPT -- INSERT: normale Werte bleiben erhalten
INSERT INTO stg_employee (emp_id, name, status, load_ts)
VALUES (3, 'Alice Meyer', 'ACTIVE', DATE '2026-12-06');

COMMIT;

PROMPT -- Ergebnis: NULLs wurden durch Defaults ersetzt
SELECT emp_id, name, status, TO_CHAR(load_ts,'YYYY-MM-DD HH24:MI:SS') AS load_ts
FROM stg_employee
ORDER BY emp_id;

PROMPT -- Hinweis zur Spec: "DEFAULT ON NULL" wirkt bei INSERT (NULL -> Default).
PROMPT -- Ein UPDATE auf NULL wird auf dieser Version als NOT-NULL-Verletzung behandelt.
PROMPT -- (siehe ORA-01407 unten; Verhalten version/spezifikationsabhaengig pruefen)

-- Erwarteter Fehler wird demonstriert, aber Skript soll weiterlaufen:
WHENEVER SQLERROR CONTINUE
PROMPT -- Versuch: UPDATE setzt explizit NULL
UPDATE stg_employee SET name = NULL WHERE emp_id = 3;
WHENEVER SQLERROR EXIT SQL.SQLCODE

PROMPT -- Row 3 bleibt unveraendert (Update wurde abgewiesen)
SELECT emp_id, name, status FROM stg_employee WHERE emp_id = 3;

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 8: Automatic PL/SQL to SQL Transpiler
PROMPT Ziel: PL/SQL-Funktion in SQL; Optimizer kann (wenn moeglich) transpilieren
PROMPT ==========================================================

PROMPT -- Funktion (bereits in 01_schema_setup.sql angelegt)
SELECT text
FROM user_source
WHERE name = 'F_NORM_AMOUNT' AND type = 'FUNCTION'
ORDER BY line;

PROMPT -- ALT (Kommentar): gleicher Aufruf, aber frueher oft teurer Kontextwechsel SQL<->PL/SQL
PROMPT -- NEU: gleicher SQL-Aufruf; 26ai/23ai kann eligible PL/SQL nach SQL transpilieren.

SELECT id, amount, factor, f_norm_amount(amount, factor) AS norm_amount
FROM fact_transpile
ORDER BY id;

PROMPT -- Explain Plan (Nachweis/Indikator; version- und optimizer-abhaengig)
EXPLAIN PLAN FOR
SELECT id, f_norm_amount(amount, factor) AS norm_amount
FROM fact_transpile;

SELECT plan_table_output
FROM TABLE(DBMS_XPLAN.DISPLAY());

select f_norm_amount(100, 2) ;

EXPLAIN PLAN FOR
select f_norm_amount(100, 2) ;

SELECT plan_table_output
FROM TABLE(DBMS_XPLAN.DISPLAY());



PROMPT -- Hinweis: Transpilation ist nicht in jedem Fall sichtbar.
PROMPT -- Bei komplexeren/eligible Funktionen kann der Plan die PL/SQL-Logik
PROMPT -- als SQL-Ausdruck zeigen (weniger Kontextwechsel). Nachweis ist
PROMPT -- versions-/optimizerabhaengig.
PROMPT -- (Derzeit) nicht eligible / verhindert Transpilation u. a. bei:
PROMPT -- - Eingebettetem SQL in der Funktion (Cursor, EXECUTE IMMEDIATE, SELECT ... INTO usw.)
PROMPT -- - Package-Variablen/-Zustand (State)
PROMPT -- - PLS_INTEGER, %TYPE/%ROWTYPE, lokalen Typen
PROMPT -- - Records/Collections/Tables, Objekt-/XML-/JSON-Typen, LONG
PROMPT -- - Lokalen (verschachtelten) Funktionen oder Aufrufen anderer PL/SQL-Funktionen (auch rekursiv)
PROMPT -- - Kontrollfluss wie LOOP, GOTO, RAISE, CASE-Statement (SQL-CASE-Ausdruck ist etwas anderes)
PROMPT -- - Transaktionslogik (COMMIT, ROLLBACK, PRAGMA AUTONOMOUS_TRANSACTION, SELECT FOR UPDATE usw.)
PROMPT -- - Verschachtelten DECLARE/BEGIN/EXCEPTION-Blöcken


PROMPT
PROMPT ==========================================================
PROMPT FEATURE 9: Calendar Functions / konsistente Zeitdimensionen
PROMPT Ziel: Zeitdimensionen konsistent aus DATE ableiten
PROMPT ==========================================================

PROMPT -- Ausgangsdaten
SELECT sale_id, TO_CHAR(sale_date,'YYYY-MM-DD') AS sale_date, amount
FROM fact_calendar_sales
ORDER BY sale_id;

PROMPT -- ALT: Formatierung per TO_CHAR (textbasiert)
SELECT
  TO_CHAR(sale_date, 'YYYY')  AS jahr,
  TO_CHAR(sale_date, 'Q')     AS quartal,
  TO_CHAR(sale_date, 'MM')    AS monat,
  SUM(amount)                 AS sum_amount
FROM fact_calendar_sales
GROUP BY TO_CHAR(sale_date, 'YYYY'), TO_CHAR(sale_date, 'Q'), TO_CHAR(sale_date, 'MM')
ORDER BY jahr, quartal, monat;

PROMPT -- NEU (im Spec-Beispiel): EXTRACT-basierte Ableitung
SELECT
  EXTRACT(YEAR  FROM sale_date) AS jahr,
  EXTRACT(MONTH FROM sale_date) AS monat,
  SUM(amount)                   AS sum_amount
FROM fact_calendar_sales
GROUP BY EXTRACT(YEAR FROM sale_date), EXTRACT(MONTH FROM sale_date)
ORDER BY jahr, monat;

PROMPT -- Praxisnah: Quartal konsistent ableiten (EXTRACT + Berechnung)
SELECT
  EXTRACT(YEAR FROM sale_date)                              AS jahr,
  TO_NUMBER(TO_CHAR(sale_date,'Q'))                         AS quartal,
  CEIL(EXTRACT(MONTH FROM sale_date)/3)                     AS quartal_calc,
  SUM(amount)                                               AS sum_amount
FROM fact_calendar_sales
GROUP BY EXTRACT(YEAR FROM sale_date),
         TO_NUMBER(TO_CHAR(sale_date,'Q')),
         CEIL(EXTRACT(MONTH FROM sale_date)/3)
ORDER BY jahr, quartal;

PROMPT -- Hinweis: EXTRACT ist nicht neu in 26ai. Der Spec-Punkt adressiert
PROMPT -- konsistente Kalender-/Zeitdimensionen; die exakte 26ai-Funktion
PROMPT -- sollte gegen die finale Release-Dokumentation validiert werden.

PROMPT
PROMPT ==========================================================
PROMPT FEATURE 10: Enhanced Materialized Views
PROMPT Ziel: MV fuer Aggregationen / Query-Optimierung im DWH
PROMPT ==========================================================

PROMPT -- Ausgangsdaten
SELECT sale_id, dept_id, TO_CHAR(sale_date,'YYYY-MM-DD') AS sale_date, sale_amount
FROM fact_mv_sales
ORDER BY sale_id;

PROMPT -- MV anlegen (aggregierte Sicht, DWH-typisch)
DROP MATERIALIZED VIEW IF EXISTS mv_sales_summary;

CREATE MATERIALIZED VIEW mv_sales_summary
  BUILD IMMEDIATE
  REFRESH COMPLETE ON DEMAND
AS
SELECT
  dept_id,
  COUNT(*)        AS cnt_sales,
  SUM(sale_amount) AS sum_amount,
  AVG(sale_amount) AS avg_amount
FROM fact_mv_sales
GROUP BY dept_id;

PROMPT -- MV-Inhalt
SELECT dept_id, cnt_sales, sum_amount, avg_amount
FROM mv_sales_summary
ORDER BY dept_id;

PROMPT -- Basistabelle aendern + MV refreshen
INSERT INTO fact_mv_sales VALUES (6, 10, DATE '2026-03-15', 1200);
COMMIT;

PROMPT -- Vor Refresh (MV noch alt)
SELECT dept_id, cnt_sales, sum_amount, avg_amount
FROM mv_sales_summary
ORDER BY dept_id;

PROMPT -- Refresh
BEGIN
  DBMS_MVIEW.REFRESH('MV_SALES_SUMMARY', method => 'C');
END;
/

PROMPT -- Nach Refresh (MV aktualisiert)
SELECT dept_id, cnt_sales, sum_amount, avg_amount
FROM mv_sales_summary
ORDER BY dept_id;

PROMPT -- Metadaten / Nachweis
SELECT mview_name, refresh_method, refresh_mode, build_mode, staleness
FROM user_mviews
WHERE mview_name = 'MV_SALES_SUMMARY';

PROMPT -- Hinweis: Die Spec formuliert "Enhanced Automatic Materialized Views".
PROMPT -- Das konkrete 26ai-Delta (Auto-MV/Advisor/Rewrite-Verhalten) ist
PROMPT -- versions- und konfigurationsabhaengig; dieses Demo zeigt den
PROMPT -- praktischen MV-Grundmechanismus auf FREEPDB1.

PROMPT
PROMPT ==========================================================
PROMPT ZUSAMMENFASSUNG: Demo-Objekte
PROMPT ==========================================================

SELECT object_type, object_name, status
FROM user_objects
WHERE object_type IN ('TABLE','VIEW','MATERIALIZED VIEW','FUNCTION','PROCEDURE')
ORDER BY object_type, object_name;

PROMPT ==========================================================
PROMPT FERTIG: Alle 10 Feature-Demos wurden ausgefuehrt.
PROMPT ==========================================================
