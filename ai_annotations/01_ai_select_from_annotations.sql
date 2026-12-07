-- ============================================================
-- 01_ai_select_from_annotations.sql
-- Liest die Schema-Annotations eines Schemas aus, leitet sie an
-- ein lokales LLM (OpenAI-kompatibel) weiter und laesst daraus
-- ein SELECT-Statement generieren.
--
-- Datenbank : Oracle 26ai Free, PDB = FREEPDB1
-- LLM       : LM Studio, http://172.17.0.1:1234/v1/chat/completions
--             (LM Studio muss auf 0.0.0.0 lauschen:
--              lms server start --bind 0.0.0.0 --port 1234)
--
-- Voraussetzung:
--   Das Demo-Schema wurde mit 00_create_demo_schema.sql angelegt.
--
-- Ausfuehrung als SYS in FREEPDB1 (ein Durchlauf):
--   docker exec -i oracle-free sqlplus -s \
--     sys/'<SYS-PASSWORT>'@//localhost:1521/FREEPDB1 as sysdba \
--     < 01_ai_select_from_annotations.sql
--
-- Das Skript erledigt:
--   Teil A : Netzwerk-ACL + Grants fuer das Ziel-Schema
--   Teil B : Prozedur ASK_LLM_FOR_SELECT im Ziel-Schema
--   Teil C : Beispielaufruf
-- ============================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE ON
SET VERIFY OFF


DEFINE LLM_HOST    = 172.17.0.1
DEFINE LLM_PORT    = 1234
--DEFINE LLM_MODEL   = llama3.1_8b_instruct_quantized_cpu
DEFINE LLM_MODEL   = qwen2.5.1-coder-7b-instruct 
--DEFINE LLM_MODEL   = gemma4-cpu-moe
--DEFINE LLM_MODEL   = google/gemma-4-e4b

-- ------------------------------------------------------------
-- Konfiguration (bei Bedarf anpassen)
-- ------------------------------------------------------------

PROMPT
PROMPT === TEIL B: Prozedur ASK_LLM_FOR_SELECT anlegen =========

CREATE OR REPLACE PROCEDURE DWH26AI_DEMO.ASK_LLM_FOR_SELECT (
  p_schema   IN  VARCHAR2,                                -- Schema, dessen Annotations gelesen werden
  p_question IN  VARCHAR2,                                -- Natuerlichsprachliche Frage
  p_llm_host IN  VARCHAR2 DEFAULT '&LLM_HOST',            -- Host des LLM
  p_llm_port IN  NUMBER   DEFAULT &LLM_PORT,              -- Port des LLM
  p_model    IN  VARCHAR2 DEFAULT '&LLM_MODEL',           -- Modellname
  p_sql      OUT CLOB                                     -- Ergebnis: generiertes SELECT
) AS
  l_annotations CLOB;
  l_prompt      CLOB;
  l_request     CLOB;
  l_response    CLOB;
  l_http_req    UTL_HTTP.req;
  l_http_resp   UTL_HTTP.resp;
  l_url         VARCHAR2(4000);
  l_buffer      VARCHAR2(32767);
  l_offset      NUMBER := 1;
  l_line        VARCHAR2(4000);
  l_sql         CLOB;

  CURSOR c_ann IS
    SELECT u.object_type,
           u.object_name,
           u.column_name,
           u.annotation_name,
           u.annotation_value
      FROM all_annotations_usage u
      JOIN all_objects o
        ON o.object_name = u.object_name
       AND o.object_type = u.object_type
     WHERE o.owner = UPPER(p_schema)
       AND u.annotation_name IS NOT NULL
     ORDER BY u.object_type, u.object_name, u.column_name, u.annotation_name;
BEGIN
  -- ----------------------------------------------------------
  -- 1. Annotations einsammeln
  -- ----------------------------------------------------------
  DBMS_LOB.createtemporary(l_annotations, TRUE);
  FOR r IN c_ann LOOP
    IF r.column_name IS NOT NULL THEN
      l_line := r.object_type || ' ' || r.object_name || '.' || r.column_name ||
                ' [' || r.annotation_name || '] = ' || r.annotation_value;
    ELSE
      l_line := r.object_type || ' ' || r.object_name ||
                ' [' || r.annotation_name || '] = ' || r.annotation_value;
    END IF;
    DBMS_LOB.writeappend(l_annotations, LENGTH(l_line) + 1, l_line || CHR(10));
  END LOOP;

  IF DBMS_LOB.getlength(l_annotations) = 0 THEN
    l_annotations := TO_CLOB('(keine Annotations gefunden)');
  END IF;

  -- ----------------------------------------------------------
  -- 2. Prompt fuer das LLM formulieren
  -- ----------------------------------------------------------
  l_prompt := 'Du bist ein Oracle-SQL-Experte. Es liegen Annotations vor. Verwende nur Oracle Syntax. Validiere dein Ergebnis mit der Tabellenstruktur.' ||
              'Gegeben sind die folgenden Schema-Annotations:' || CHR(10) ||
              l_annotations || CHR(10) || CHR(10) ||
              'Erzeuge ein SELECT-Statement fuer die folgende Frage: ' ||
              p_question || CHR(10) ||
              'Gib nur das SQL-Statement zurueck, ohne Erklaerungen, ohne Markdown.';

  -- ----------------------------------------------------------
  -- 3. JSON-Request (OpenAI-kompatibel) aufbauen
  -- ----------------------------------------------------------
  SELECT JSON_OBJECT(
           'model'       VALUE p_model,
           'messages'    VALUE JSON_ARRAY(
                              JSON_OBJECT('role' VALUE 'user', 'content' VALUE l_prompt)
                            ),
           'temperature' VALUE 0,
           'max_tokens'  VALUE 1024
         )
    INTO l_request
    FROM dual;

  -- ----------------------------------------------------------
  -- 4. HTTP-POST an das LLM
  -- ----------------------------------------------------------
  l_url := 'http://' || p_llm_host || ':' || p_llm_port || '/v1/chat/completions';

  l_http_req := UTL_HTTP.begin_request(
                  url          => l_url,
                  method       => 'POST',
                  http_version => UTL_HTTP.http_version_1_1
                );
  UTL_HTTP.set_header(l_http_req, 'Content-Type', 'application/json');
  UTL_HTTP.set_header(l_http_req, 'Content-Length', DBMS_LOB.getlength(l_request));

  l_offset := 1;
  WHILE l_offset <= DBMS_LOB.getlength(l_request) LOOP
    l_buffer := DBMS_LOB.substr(l_request, 32767, l_offset);
    UTL_HTTP.write_text(l_http_req, l_buffer);
    l_offset := l_offset + LENGTH(l_buffer);
  END LOOP;

  l_http_resp := UTL_HTTP.get_response(l_http_req);

  -- ----------------------------------------------------------
  -- 5. Antwort einlesen
  -- ----------------------------------------------------------
  DBMS_LOB.createtemporary(l_response, TRUE);
  BEGIN
    LOOP
      UTL_HTTP.read_text(l_http_resp, l_buffer, 32767);
      DBMS_LOB.writeappend(l_response, LENGTH(l_buffer), l_buffer);
    END LOOP;
  EXCEPTION
    WHEN UTL_HTTP.end_of_body THEN
      NULL;
  END;
  UTL_HTTP.end_response(l_http_resp);

  -- ----------------------------------------------------------
  -- 6. Antwort parsen
  -- ----------------------------------------------------------
  l_sql := JSON_VALUE(l_response, '$.choices[0].message.content' RETURNING CLOB);
  IF l_sql IS NULL THEN
    l_sql := 'FEHLER: ' || JSON_VALUE(l_response, '$.error.message' RETURNING CLOB);
  END IF;

  p_sql := l_sql;

EXCEPTION
  WHEN OTHERS THEN
    p_sql := 'FEHLER: ' || SQLERRM;
    BEGIN
      UTL_HTTP.end_response(l_http_resp);
    EXCEPTION
      WHEN OTHERS THEN NULL;
    END;
END;
/

SHOW ERRORS

PROMPT
PROMPT === TEIL C: Beispielaufruf ===============================

DECLARE
  l_sql CLOB;
BEGIN
  DWH26AI_DEMO.ASK_LLM_FOR_SELECT(
    p_schema   => 'DWH26AI_DEMO',
    p_question => 'Liste aller Kunden mit ihrer E-Mail-Adresse und der Summe ihrer Bestellungen, sortiert nach Summe absteigend.',
    p_sql      => l_sql
  );
  DBMS_OUTPUT.PUT_LINE('--- Generiertes SQL ---');
  DBMS_OUTPUT.PUT_LINE(DBMS_LOB.SUBSTR(l_sql, 4000, 1));
END;
/
 
 
 
 
 
DECLARE
  l_sql CLOB;
BEGIN
  DWH26AI_DEMO.ASK_LLM_FOR_SELECT(
    p_schema   => 'DWH26AI_DEMO',
    p_question => 'Wer ist der einzige EMP der PRESIDENT ist ?',
    p_sql      => l_sql
  );
  DBMS_OUTPUT.PUT_LINE('--- Generiertes SQL ---');
  DBMS_OUTPUT.PUT_LINE(DBMS_LOB.SUBSTR(l_sql, 4000, 1));
END;
/
 
--SELECT ENAME FROM EMP WHERE JOB = 'PRESIDENT';
--SELECT ENAME FROM EMP WHERE JOB = 'PRESIDENT' AND MGR IS NULL

PROMPT
PROMPT === 01_ai_select_from_annotations.sql abgeschlossen ======
EXIT;
