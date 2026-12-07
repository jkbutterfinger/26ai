-- ============================================================
-- run_all.sql
-- Master-Skript: Oracle 26ai Feature-Demo (FREEPDB1)
--
-- Empfohlene Ausführung (3 getrennte Verbindungen):
--
--   # 1) Als SYS/SYSTEM: User anlegen
--   sqlplus sys/<pwd>@//localhost:1521/FREEPDB1 as sysdba @sql/00_sys_create_user.sql
--
--   # 2) Als Demo-User: Schema + Daten
--   sqlplus dwh26ai_demo/demo_26ai@//localhost:1521/FREEPDB1 @sql/01_schema_setup.sql
--
--   # 3) Als Demo-User: 10 Feature-Demos
--   sqlplus dwh26ai_demo/demo_26ai@//localhost:1521/FREEPDB1 @sql/02_demo_10_features.sql
--
-- Docker-Variante (Oracle Free Container "oracle-free"):
--   docker cp sql/. oracle-free:/tmp/sql/
--   docker exec oracle-free bash -lc "/opt/oracle/product/26ai/dbhomeFree/bin/sqlplus -s / as sysdba @/tmp/sql/00_sys_create_user.sql"
--   docker exec oracle-free bash -lc "/opt/oracle/product/26ai/dbhomeFree/bin/sqlplus -s dwh26ai_demo/demo_26ai@//localhost:1521/FREEPDB1 @/tmp/sql/01_schema_setup.sql"
--   docker exec oracle-free bash -lc "/opt/oracle/product/26ai/dbhomeFree/bin/sqlplus -s dwh26ai_demo/demo_26ai@//localhost:1521/FREEPDB1 @/tmp/sql/02_demo_10_features.sql"
--
-- Optional Cleanup:
--   sqlplus sys/<pwd>@//localhost:1521/FREEPDB1 as sysdba @sql/03_cleanup.sql
-- ============================================================

PROMPT ==========================================================
PROMPT run_all.sql ist eine Orchestrierungs-Anleitung.
PROMPT Bitte die drei Schritte separat ausfuehren (siehe Kommentare).
PROMPT Grund: User-Wechsel erfordert separate Connections.
PROMPT ==========================================================
