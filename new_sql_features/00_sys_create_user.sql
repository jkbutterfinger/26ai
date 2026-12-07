-- ============================================================
-- 00_sys_create_user.sql
-- Oracle 26ai Feature-Demo: User/Schema anlegen
-- Ausführung: als SYS oder SYSTEM auf FREEPDB1
--
-- Beispiel (im Docker-Container oracle-free):
--   docker exec -i oracle-free bash -lc \
--     "/opt/oracle/product/26ai/dbhomeFree/bin/sqlplus -s sys/Welcome123@//localhost:1521/FREEPDB1 as sysdba @/tmp/00_sys_create_user.sql"
--
-- Oder lokal mit sqlplus:
--   sqlplus sys/<pwd>@//localhost:1521/FREEPDB1 as sysdba @sql/00_sys_create_user.sql
-- ============================================================
#conn sys/changeoninstall#1@localhost:1521/FREEPDB1 as sysdba;


#WHENEVER SQLERROR EXIT SQL.SQLCODE

SET ECHO ON
SET FEEDBACK ON
SET LINESIZE 200
SET PAGESIZE 100
SET SERVEROUTPUT ON
SET DEFINE OFF

PROMPT ==========================================================
PROMPT 00: User/Schema Setup fuer Oracle 26ai Feature-Demo
PROMPT ==========================================================

-- Sicherstellen, dass wir in FREEPDB1 sind (Fehler ignorieren falls bereits dort)
WHENEVER SQLERROR CONTINUE
ALTER SESSION SET CONTAINER = FREEPDB1;
WHENEVER SQLERROR EXIT SQL.SQLCODE

PROMPT Aktuelle Container/DB:
SELECT sys_context('USERENV','CON_NAME') AS con_name,
       sys_context('USERENV','DB_NAME')  AS db_name,
       user                              AS current_user
FROM dual;

pause;

-- ------------------------------------------------------------
-- Idempotenter Pre-Cleanup: bestehenden Demo-User entfernen
-- (nutzt IF EXISTS - Feature aus der Demo, hier pragmatisch)
-- ------------------------------------------------------------
PROMPT
PROMPT -- Bestehenden Demo-User entfernen (falls vorhanden)
DECLARE
  v_count NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_count FROM dba_users WHERE username = 'DWH26AI_DEMO';
  IF v_count > 0 THEN
    EXECUTE IMMEDIATE 'DROP USER DWH26AI_DEMO CASCADE';
    DBMS_OUTPUT.PUT_LINE('User DWH26AI_DEMO wurde geloescht.');
  ELSE
    DBMS_OUTPUT.PUT_LINE('User DWH26AI_DEMO existiert nicht - kein Drop noetig.');
  END IF;
END;
/
pause;
-- ------------------------------------------------------------
-- Demo-User anlegen
-- ------------------------------------------------------------
PROMPT
PROMPT -- Demo-User anlegen
CREATE USER dwh26ai_demo IDENTIFIED BY "demo_26ai"
  DEFAULT TABLESPACE USERS
  TEMPORARY TABLESPACE TEMP
  QUOTA UNLIMITED ON USERS;
pause;
-- ------------------------------------------------------------
-- Minimal notwendige Grants
-- ------------------------------------------------------------
PROMPT
PROMPT -- Grants vergeben
GRANT CREATE SESSION TO dwh26ai_demo;
GRANT CREATE TABLE TO dwh26ai_demo;
GRANT CREATE VIEW TO dwh26ai_demo;
GRANT CREATE SEQUENCE TO dwh26ai_demo;
GRANT CREATE PROCEDURE TO dwh26ai_demo;
GRANT CREATE TRIGGER TO dwh26ai_demo;
GRANT CREATE TYPE TO dwh26ai_demo;
GRANT CREATE MATERIALIZED VIEW TO dwh26ai_demo;
GRANT CREATE SYNONYM TO dwh26ai_demo;

-- Fuer EXPLAIN PLAN / Plan-Ausgaben
GRANT SELECT ON v_$sql TO dwh26ai_demo;
GRANT SELECT ON v_$sql_plan TO dwh26ai_demo;
GRANT SELECT ON v_$sql_plan_statistics_all TO dwh26ai_demo;

PROMPT
PROMPT -- Pruefung: User angelegt
SELECT username, default_tablespace, temporary_tablespace, account_status
FROM dba_users
WHERE username = 'DWH26AI_DEMO';

PROMPT
PROMPT -- Pruefung: Grants
SELECT privilege
FROM dba_sys_privs
WHERE grantee = 'DWH26AI_DEMO'
ORDER BY privilege;


pause;


PROMPT ==========================================================
PROMPT 00: Fertig. Demo-User DWH26AI_DEMO ist bereit.
PROMPT     Passwort: demo_26ai
PROMPT     Naechster Schritt: 01_schema_setup.sql als DWH26AI_DEMO
PROMPT ==========================================================
