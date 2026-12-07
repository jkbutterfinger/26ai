-- ============================================================
-- 99_cleanup_demo.sql
-- Aufraeumen des Demo-Setups:
--   - Netzwerk-ACL llm_acl_<schema>.xml entfernen (Zuweisung + ACL)
--   - Demo-Benutzer ANNOTEST inkl. aller Objekte entfernen
--
-- Datenbank : Oracle 26ai Free, PDB = FREEPDB1
--
-- Ausfuehrung als SYS in FREEPDB1:
--   docker exec -i oracle-free sqlplus -s \
--     sys/'<SYS-PASSWORT>'@//localhost:1521/FREEPDB1 as sysdba \
--     < 99_cleanup_demo.sql
--
-- Das Skript ist mehrfach ausfuehrbar (idempotent): nicht vorhandene
-- Objekte werden ohne Fehler uebersprungen.
-- ============================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE ON
SET VERIFY OFF

-- Muss zu 00_create_demo_schema.sql / 01_ai_select_from_annotations.sql passen
DEFINE DEMO_SCHEMA = ANNOTEST
DEFINE LLM_HOST    = 172.17.0.1
DEFINE LLM_PORT    = 1234

PROMPT
PROMPT === 1. Netzwerk-ACL entfernen ===========================

DECLARE
  l_host   VARCHAR2(255) := '&LLM_HOST';
  l_port   NUMBER        := &LLM_PORT;
  l_schema VARCHAR2(128) := '&DEMO_SCHEMA';
  l_acl    VARCHAR2(255) := 'llm_acl_' || LOWER(l_schema) || '.xml';
BEGIN
  -- Zuweisung aufheben (falls vorhanden)
  BEGIN
    DBMS_NETWORK_ACL_ADMIN.UNASSIGN_ACL(
      acl        => l_acl,
      host       => l_host,
      lower_port => l_port,
      upper_port => l_port
    );
    DBMS_OUTPUT.PUT_LINE('ACL-Zuweisung entfernt: ' || l_acl);
  EXCEPTION
    WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('Keine ACL-Zuweisung zu entfernen (' || SQLERRM || ').');
  END;

  -- ACL selbst loeschen (falls vorhanden)
  BEGIN
    DBMS_NETWORK_ACL_ADMIN.DROP_ACL(acl => l_acl);
    DBMS_OUTPUT.PUT_LINE('ACL geloescht: ' || l_acl);
  EXCEPTION
    WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('ACL nicht geloescht (' || SQLERRM || ').');
  END;

  COMMIT;
END;
/

PROMPT
PROMPT === 2. Demo-Benutzer entfernen ==========================

DECLARE
  l_schema VARCHAR2(128) := '&DEMO_SCHEMA';
BEGIN
  EXECUTE IMMEDIATE 'DROP USER ' || l_schema || ' CASCADE';
  DBMS_OUTPUT.PUT_LINE('Benutzer ' || l_schema || ' inkl. aller Objekte geloescht.');
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE = -1918 THEN          -- ORA-01918: user does not exist
      DBMS_OUTPUT.PUT_LINE('Benutzer ' || l_schema || ' existiert nicht - nichts zu tun.');
    ELSE
      RAISE;
    END IF;
END;
/

PROMPT
PROMPT === 3. Kontrolle ========================================

SET PAGESIZE 50
SET LINESIZE 160
COLUMN host FORMAT A18
COLUMN acl  FORMAT A45

PROMPT --- Benutzer (sollte leer sein)
SELECT username
  FROM dba_users
 WHERE username = '&DEMO_SCHEMA';

PROMPT --- ACL fuer den LLM-Host (sollte leer sein)
SELECT host, lower_port, upper_port, acl
  FROM dba_network_acls
 WHERE host = '&LLM_HOST';

PROMPT
PROMPT === 99_cleanup_demo.sql abgeschlossen ====================
EXIT;
