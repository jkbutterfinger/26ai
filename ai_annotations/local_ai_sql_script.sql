-- =============================================
-- Oracle 26ai: Local AI Endpoint Calls from SQL
-- =============================================
-- Dieses Skript demonstriert den Aufruf lokaler KI-Modelle
-- ueber UTL_HTTP gegen einen OpenAI-kompatiblen Endpunkt.
--
-- Standard-Endpunkt in diesem Skript: LM Studio auf Port 1234
--   http://127.0.0.1:1234/v1
--   Modelle (Stand hier): google/gemma-4-e4b, gemma4-cpu-moe,
--                         llama3.1_8b_instruct_quantized_cpu,
--                         text-embedding-nomic-embed-text-v1.5
--
-- Konfiguration: siehe DEFINE-Block in "Schritt 0".
--   LLM_HOST  = 172.17.0.1  (Docker-Bridge, Oracle im Container)
--               native DB ohne Docker: 127.0.0.1
--   LLM_PORT  = 1234
--   LLM_MODEL = google/gemma-4-e4b
--
-- WICHTIG (Oracle im Docker-Container, z.B. "oracle-free"):
--   Im Container zeigt 127.0.0.1 auf den Container selbst, NICHT auf
--   den Host. Dort den Host-Gateway verwenden (Docker-Bridge):
--       LLM_HOST = 172.17.0.1
--   und den Host-Port fuer den Container freigeben, z.B. (als root):
--       sudo ufw allow in on docker0 to any port 1234 proto tcp
--   Alternativ LM Studio "Serve on Local Network" aktivieren und die
--   Host-IP (z.B. 192.168.x.y) als LLM_HOST eintragen.
--   Oder die DB mit "--network host" betreiben (dann ist 127.0.0.1 ok).
--
-- Voraussetzung:
--   - LM Studio Server laeuft auf Port 1234
--   - UTL_HTTP ist nutzbar (EXECUTE ist standardmaessig PUBLIC)
--   - ACL fuer Netzwerkzugriffe (Schritt 1, einmalig als SYS/SYSTEM)
-- =============================================

SET SERVEROUTPUT ON SIZE UNLIMITED;
SET LINESIZE 200;
SET PAGESIZE 100;
SET DEFINE ON;

-- =============================================
-- Schritt 0: Konfiguration (hier anpassen)
-- =============================================
DEFINE LLM_HOST  = 172.17.0.1
DEFINE LLM_PORT  = 1234
--DEFINE LLM_MODEL = google/gemma-4-e4b
DEFINE LLM_MODEL = qwen2.5.1-coder-7b-instruct 
DEFINE APP_USER  = DWH26AI_DEMO
DEFINE PDB_NAME  = FREEPDB1

PROMPT ==========================================================
PROMPT  Endpunkt: http://&LLM_HOST:&LLM_PORT   Modell: &LLM_MODEL
PROMPT  DB-User : &APP_USER
PROMPT ==========================================================

-- =============================================
-- Schritt 1: ACL fuer UTL_HTTP konfigurieren
-- ------------------------------------------------------------
-- Einmalig als SYS/SYSTEM ausfuehren. Laeuft das Skript als
-- normaler User, wird dieser Block uebersprungen (Hinweis unten).
-- =============================================

-- 1a) Falls als SYS/SYSTEM aus CDB$ROOT gestartet: in die PDB wechseln.
BEGIN
   IF SYS_CONTEXT('USERENV','CURRENT_USER') IN ('SYS','SYSTEM')
      AND SYS_CONTEXT('USERENV','CON_NAME') <> '&PDB_NAME' THEN
      EXECUTE IMMEDIATE 'ALTER SESSION SET CONTAINER = &PDB_NAME';
   END IF;
EXCEPTION
   WHEN OTHERS THEN
      NULL;  -- als normaler User: ignorieren
END;
/

-- SERVEROUTPUT nach evtl. Container-Wechsel erneut aktivieren
SET SERVEROUTPUT ON SIZE UNLIMITED;

-- 1b) ACL-Privileg "connect" fuer den App-User setzen
DECLARE
   v_user VARCHAR2(128) := '&APP_USER';
   v_host VARCHAR2(4000) := '&LLM_HOST';
BEGIN
   -- Dynamisches SQL: laeuft der Block als normaler User, wird der
   -- Fehler (fehlende Rechte) zur Laufzeit abgefangen statt beim Parsen.
   EXECUTE IMMEDIATE
      'BEGIN DBMS_NETWORK_ACL_ADMIN.APPEND_HOST_ACE('
      || 'host => ''' || v_host || ''','
      || 'ace  => xs$ace_type('
      || '          privilege_list => xs$name_list(''connect''),'
      || '          principal_name => ''' || v_user || ''','
      || '          principal_type => xs_acl.ptype_db)); END;';
   DBMS_OUTPUT.PUT_LINE('ACL: connect fuer ' || v_user ||
                        ' auf ' || v_host || ' gesetzt.');
EXCEPTION
   WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('ACL-Setup uebersprungen/fehlgeschlagen: ' || SQLERRM);
      DBMS_OUTPUT.PUT_LINE('  -> Schritt 1 einmalig als SYS/SYSTEM ausfuehren.');
END;
/

PROMPT
PROMPT -- Kontrolle: ACL-Privilegien des aktuellen Users
PROMPT -- (als APP_USER ausfuehren zeigt dessen connect-Grant)
SELECT host, lower_port, upper_port, privilege, status
FROM   user_network_acl_privileges;

-- =============================================
-- Schritt 2: Lokale KI-Funktionen definieren
-- =============================================

-- 2.1 Auflisten der am Endpunkt verfuegbaren Modelle (GET /v1/models)
CREATE OR REPLACE FUNCTION get_local_models(
   p_endpoint IN VARCHAR2 DEFAULT NULL
) RETURN CLOB IS
   l_base     VARCHAR2(4000);
   l_request  UTL_HTTP.req;
   l_response UTL_HTTP.resp;
   l_text     CLOB;
   l_buffer   VARCHAR2(32767);
   l_status   NUMBER;
BEGIN
   l_base := NVL(p_endpoint, 'http://&LLM_HOST:&LLM_PORT');

   -- Timeout grosszuegig: CPU-Inferenz kann > 60s dauern
   UTL_HTTP.set_transfer_timeout(300);
   l_request := UTL_HTTP.begin_request(
                   url          => l_base || '/v1/models',
                   method       => 'GET',
                   http_version => 'HTTP/1.1');
   UTL_HTTP.set_header(l_request, 'Accept', 'application/json');
   UTL_HTTP.set_header(l_request, 'Authorization', 'Bearer lm-studio');

   l_response := UTL_HTTP.get_response(l_request);
   l_status   := l_response.status_code;

   BEGIN
      LOOP
         UTL_HTTP.read_text(l_response, l_buffer, 32767);
         l_text := l_text || l_buffer;
      END LOOP;
   EXCEPTION
      WHEN UTL_HTTP.end_of_body THEN
         NULL;
   END;

   UTL_HTTP.end_response(l_response);

   IF l_status <> 200 THEN
      RAISE_APPLICATION_ERROR(-20001,
         'HTTP ' || l_status || ': ' || DBMS_LOB.SUBSTR(l_text, 3000, 1));
   END IF;

   RETURN l_text;
END;
/

-- 2.2 Chat-Aufruf (POST /v1/chat/completions)
CREATE OR REPLACE FUNCTION call_local_llama(
   p_prompt   IN VARCHAR2,
   p_endpoint IN VARCHAR2 DEFAULT NULL,
   p_model    IN VARCHAR2 DEFAULT '&LLM_MODEL'
) RETURN CLOB IS
   l_base     VARCHAR2(4000);
   l_request  UTL_HTTP.req;
   l_response UTL_HTTP.resp;
   l_payload  VARCHAR2(32767);
   l_text     CLOB;
   l_buffer   VARCHAR2(32767);
   l_esc      VARCHAR2(32767);
   l_status   NUMBER;
BEGIN
   l_base := NVL(p_endpoint, 'http://&LLM_HOST:&LLM_PORT');

   -- CPU-Inferenz kann laenger dauern als der Default (60s)
   UTL_HTTP.set_transfer_timeout(300);

   -- Prompt JSON-sicher escapen (Backslash zuerst!)
   l_esc := p_prompt;
   l_esc := REPLACE(l_esc, '\',    '\\');
   l_esc := REPLACE(l_esc, '"',    '\"');
   l_esc := REPLACE(l_esc, chr(13), '\r');
   l_esc := REPLACE(l_esc, chr(10), '\n');
   l_esc := REPLACE(l_esc, chr(9),  '\t');
   l_esc := REGEXP_REPLACE(l_esc, '[[:cntrl:]]', ' ');

   -- OpenAI-kompatibler Payload
   l_payload := '{"model":"' || p_model || '",'
             || '"messages":[{"role":"user","content":"' || l_esc || '"}],'
             || '"temperature":0.7,"max_tokens":1024,"stream":false}';

   l_request := UTL_HTTP.begin_request(
                   url          => l_base || '/v1/chat/completions',
                   method       => 'POST',
                   http_version => 'HTTP/1.1');
   UTL_HTTP.set_header(l_request, 'Content-Type', 'application/json; charset=utf-8');
   UTL_HTTP.set_header(l_request, 'Accept', 'application/json');
   UTL_HTTP.set_header(l_request, 'Authorization', 'Bearer lm-studio');
   UTL_HTTP.set_header(l_request, 'Content-Length', TO_CHAR(LENGTHB(l_payload)));
   UTL_HTTP.write_text(l_request, l_payload);

   l_response := UTL_HTTP.get_response(l_request);
   l_status   := l_response.status_code;

   BEGIN
      LOOP
         UTL_HTTP.read_text(l_response, l_buffer, 32767);
         l_text := l_text || l_buffer;
      END LOOP;
   EXCEPTION
      WHEN UTL_HTTP.end_of_body THEN
         NULL;
   END;

   UTL_HTTP.end_response(l_response);

   IF l_status <> 200 THEN
      RAISE_APPLICATION_ERROR(-20001,
         'HTTP ' || l_status || ': ' || DBMS_LOB.SUBSTR(l_text, 3000, 1));
   END IF;

   RETURN l_text;
END;
/

-- 2.3 Nur den Antworttext extrahieren (JSON -> choices[0].message.content)
CREATE OR REPLACE FUNCTION call_local_llama_text(
   p_prompt   IN VARCHAR2,
   p_endpoint IN VARCHAR2 DEFAULT NULL,
   p_model    IN VARCHAR2 DEFAULT '&LLM_MODEL'
) RETURN CLOB IS
   l_json CLOB;
   l_out  CLOB;
BEGIN
   l_json := call_local_llama(p_prompt, p_endpoint, p_model);
   BEGIN
      l_out := JSON_VALUE(l_json, '$.choices[0].message.content' RETURNING CLOB);
   EXCEPTION
      WHEN OTHERS THEN
         l_out := NULL;
   END;
   RETURN NVL(l_out, l_json);
END;
/

-- =============================================
-- Schritt 2a: Verbindungstest + Testaufruf (Port 1234)
-- =============================================
DECLARE
   l_models CLOB;
   l_result CLOB;
BEGIN
   BEGIN
      l_models := get_local_models();
      DBMS_OUTPUT.PUT_LINE('--- Verfuegbare Modelle (Port &LLM_PORT) ---');
      DBMS_OUTPUT.PUT_LINE(DBMS_LOB.SUBSTR(l_models, 3000, 1));
   EXCEPTION
      WHEN OTHERS THEN
         DBMS_OUTPUT.PUT_LINE('--- Modell-Liste nicht abrufbar: ' || SQLERRM || ' ---');
   END;

   BEGIN
      l_result := call_local_llama_text(
         p_prompt => 'Liste die wichtigsten Features der Oracle Database 26ai auf.');
      DBMS_OUTPUT.PUT_LINE('--- Antwort von lokalem Modell (Port &LLM_PORT) ---');
      DBMS_OUTPUT.PUT_LINE(l_result);
   EXCEPTION
      WHEN OTHERS THEN
         DBMS_OUTPUT.PUT_LINE('--- Aufruf fehlgeschlagen: ' || SQLERRM || ' ---');
         DBMS_OUTPUT.PUT_LINE('    Pruefen: LM Studio auf &LLM_HOST:&LLM_PORT, ACL (Schritt 1)'
                              || ' und bei Docker die Host-Firewall/Host-Gateway.');
   END;
END;
/

-- =============================================
-- Schritt 3: Spezifische Use Cases fuer DWH
-- =============================================

-- 3.1 Generierung von SQL aus natuerlicher Sprache
DECLARE
   l_result CLOB;
BEGIN
   l_result := call_local_llama_text(
      p_prompt => 'Schreibe ein SQL SELECT Statement, um die Anzahl der Mitarbeiter pro Abteilung aus der Tabelle EMP zu zaehlen. Gib nur das SQL Statement zurueck, keinen Text davor oder danach.');
   DBMS_OUTPUT.PUT_LINE('--- Generiertes SQL fuer Aggregation ---');
   DBMS_OUTPUT.PUT_LINE(l_result);
EXCEPTION
   WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('--- Fehler 3.1: ' || SQLERRM || ' ---');
      DBMS_OUTPUT.PUT_LINE('    Pruefen: LM Studio auf &LLM_HOST:&LLM_PORT und ACL (Schritt 1).');
END;
/

-- 3.2 Klassifizierung von Daten
DECLARE
   l_result CLOB;
BEGIN
   l_result := call_local_llama_text(
      p_prompt => 'Klassifiziere die folgenden Job-Titel in Kategorien: CLERK, MANAGER, SALESMAN, ANALYST, PRESIDENT. Titel: SMITH, CLERK; ALLEN, SALESMAN; JONES, MANAGER; SCOTT, ANALYST; KING, PRESIDENT. Gib die Zuordnung als JSON zurueck.');
   DBMS_OUTPUT.PUT_LINE('--- Job-Klassifizierung ---');
   DBMS_OUTPUT.PUT_LINE(l_result);
EXCEPTION
   WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('--- Fehler 3.2: ' || SQLERRM || ' ---');
      DBMS_OUTPUT.PUT_LINE('    Pruefen: LM Studio auf &LLM_HOST:&LLM_PORT und ACL (Schritt 1).');
END;
/

-- 3.3 Zusammenfassung von Textdaten
DECLARE
   l_result CLOB;
BEGIN
   l_result := call_local_llama_text(
      p_prompt => 'Fasse die folgenden Mitarbeiter-Namen kurz zusammen: SMITH, ALLEN, WARD, JONES, MARTIN, BLAKE, CLARK, SCOTT, KING, TURNER, ADAMS, JAMES, FORD, MILLER. Gib eine kurze Zusammenfassung der Berufsbezeichnungen aus.');
   DBMS_OUTPUT.PUT_LINE('--- Berufs-Zusammenfassung ---');
   DBMS_OUTPUT.PUT_LINE(l_result);
EXCEPTION
   WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('--- Fehler 3.3: ' || SQLERRM || ' ---');
      DBMS_OUTPUT.PUT_LINE('    Pruefen: LM Studio auf &LLM_HOST:&LLM_PORT und ACL (Schritt 1).');
END;
/

-- =============================================
-- Schritt 4: Fehlerbehandlung
-- =============================================

-- 4.1 Nicht existierender Port
DECLARE
   l_result CLOB;
BEGIN
   BEGIN
      l_result := call_local_llama(
         p_prompt   => 'Test',
         p_endpoint => 'http://127.0.0.1:9999');
   EXCEPTION
      WHEN OTHERS THEN
         DBMS_OUTPUT.PUT_LINE('--- Fehlerbehandlung: Verbindung fehlgeschlagen ---');
         DBMS_OUTPUT.PUT_LINE('    ' || SQLERRM);
         DBMS_OUTPUT.PUT_LINE('    (Erwartet: Port 9999 existiert nicht.)');
   END;
END;
/

-- =============================================
-- Fazit
-- =============================================

PROMPT =================================================================
PROMPT Lokale AI-Endpunkte fuer Oracle 26ai SQL-Zugriffe
PROMPT =================================================================
PROMPT Endpunkt (konfiguriert): http://&LLM_HOST:&LLM_PORT
PROMPT Standardmodell         : &LLM_MODEL
PROMPT =================================================================
PROMPT Verwendung in SQL:
PROMPT   SELECT call_local_llama_text('Prompt') FROM dual;
PROMPT   SELECT call_local_llama('Prompt') FROM dual;   -- Roh-JSON
PROMPT   SELECT get_local_models() FROM dual;           -- Modell-Liste
PROMPT =================================================================
PROMPT Hinweis: UTL_HTTP braucht ACL-Berechtigungen (Schritt 1) und
PROMPT der LM-Studio-Server muss auf &LLM_HOST:&LLM_PORT erreichbar sein.
PROMPT =================================================================
