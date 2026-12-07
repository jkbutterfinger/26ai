-- ============================================================
-- 03_cleanup.sql
-- Oracle 26ai Feature-Demo: Cleanup (optional)
-- Ausführung: als SYS oder SYSTEM auf FREEPDB1
-- ============================================================

WHENEVER SQLERROR EXIT SQL.SQLCODE

SET ECHO ON
SET FEEDBACK ON
SET LINESIZE 200
SET PAGESIZE 100
SET SERVEROUTPUT ON
SET DEFINE OFF

PROMPT ==========================================================
PROMPT 03: Cleanup Demo-User/Objekte
PROMPT ==========================================================

-- Sicherstellen, dass wir in FREEPDB1 sind (Fehler ignorieren falls bereits dort)
WHENEVER SQLERROR CONTINUE
ALTER SESSION SET CONTAINER = FREEPDB1;
WHENEVER SQLERROR EXIT SQL.SQLCODE

DECLARE
  v_count NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_count FROM dba_users WHERE username = 'DWH26AI_DEMO';
  IF v_count > 0 THEN
    EXECUTE IMMEDIATE 'DROP USER DWH26AI_DEMO CASCADE';
    DBMS_OUTPUT.PUT_LINE('User DWH26AI_DEMO wurde geloescht.');
  ELSE
    DBMS_OUTPUT.PUT_LINE('User DWH26AI_DEMO existiert nicht.');
  END IF;
END;
/

PROMPT ==========================================================
PROMPT 03: Cleanup fertig.
PROMPT ==========================================================
