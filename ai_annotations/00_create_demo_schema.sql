-- ============================================================
-- 00_create_demo_schema.sql
-- Pre-Step: Demo-Schema DWH26AI_DEMO mit Tabellen, Annotations und Daten
--   Tabellen: DEPT, EMP (klassisches EMP/DEPT-Demo), DIM_KUNDE (SCD2),
--            FACT_ORDERS (Faktentabelle)
--
-- Datenbank : Oracle 26ai Free, PDB = FREEPDB1
--
-- Ausführung als SYS in FREEPDB1:
--   docker exec -i oracle-free sqlplus -s \
--     sys/'<SYS-PASSWORT>'@//localhost:1521/FREEPDB1 as sysdba \
--     < 00_create_demo_schema.sql
--
-- Hinweis: Das Schema wird bei jedem Lauf neu angelegt (DROP + CREATE).
-- ============================================================

SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE ON
SET ECHO OFF

DEFINE DEMO_SCHEMA = DWH26AI_DEMO 
 
GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE, CREATE PROCEDURE TO &DEMO_SCHEMA;
GRANT EXECUTE ON UTL_HTTP             TO &DEMO_SCHEMA;
GRANT SELECT  ON ALL_ANNOTATIONS_USAGE TO &DEMO_SCHEMA;
GRANT SELECT  ON ALL_OBJECTS           TO &DEMO_SCHEMA;


DEFINE LLM_HOST    = 172.17.0.1
DEFINE LLM_PORT    = 1234
DEFINE LLM_MODEL   = llama3.1_8b_instruct_quantized_cpu

PROMPT
PROMPT === TEIL A: Netzwerk-ACL und Grants =====================

DECLARE
  l_host   VARCHAR2(255) := '&LLM_HOST';
  l_port   NUMBER        := &LLM_PORT;
  l_schema VARCHAR2(128) := 'DWH26AI_DEMO';
  l_acl    VARCHAR2(255) := 'llm_acl_' || LOWER(l_schema) || '.xml';
BEGIN
  -- ACL anlegen, falls noch nicht vorhanden
  BEGIN
    DBMS_NETWORK_ACL_ADMIN.CREATE_ACL(
      acl         => l_acl,
      description => 'Allow ' || l_schema || ' to connect to local LLM',
      principal   => l_schema,
      is_grant    => TRUE,
      privilege   => 'connect'
    );
    DBMS_OUTPUT.PUT_LINE('ACL angelegt: ' || l_acl);
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE != -46212 THEN -- ACL existiert bereits
        RAISE;
      END IF;
      DBMS_OUTPUT.PUT_LINE('ACL existiert bereits: ' || l_acl);
  END;

  -- Privileg sicherstellen (wichtig, wenn das Schema neu angelegt wurde:
  -- ein DROP USER entfernt den zugehoerigen ACE aus der ACL)
  DBMS_NETWORK_ACL_ADMIN.ADD_PRIVILEGE(
    acl       => l_acl,
    principal => l_schema,
    is_grant  => TRUE,
    privilege => 'connect'
  );

  -- ACL dem Host/Port zuweisen
  DBMS_NETWORK_ACL_ADMIN.ASSIGN_ACL(
    acl        => l_acl,
    host       => l_host,
    lower_port => l_port,
    upper_port => l_port
  );

  COMMIT;
  DBMS_OUTPUT.PUT_LINE('ACL ' || l_acl || ' -> ' || l_host || ':' || l_port);
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('ACL-Fehler: ' || SQLERRM);
    RAISE;
END;
/
 
PROMPT
PROMPT === 2. Tabellen DEPT / EMP / DIM_KUNDE / FACT_ORDERS anlegen ==

-- Klassisches EMP/DEPT-Demo (SCOTT-Stil)
CREATE TABLE DWH26AI_DEMO.DEPT (
  deptno NUMBER(2)      NOT NULL,
  dname  VARCHAR2(14),
  loc    VARCHAR2(13),
  CONSTRAINT pk_dept PRIMARY KEY (deptno)
);

CREATE TABLE DWH26AI_DEMO.EMP (
  empno    NUMBER(4)      NOT NULL,
  ename    VARCHAR2(10),
  job      VARCHAR2(9),
  mgr      NUMBER(4),
  hiredate DATE,
  sal      NUMBER(7,2),
  comm     NUMBER(7,2),
  deptno   NUMBER(2),
  CONSTRAINT pk_emp PRIMARY KEY (empno),
  CONSTRAINT fk_emp_dept FOREIGN KEY (deptno)
    REFERENCES DWH26AI_DEMO.DEPT (deptno)
);

 

ALTER TABLE DWH26AI_DEMO.DEPT ANNOTATIONS (
  ADD Description 'Abteilungen',
  ADD Owner       'DWH'
);

ALTER TABLE DWH26AI_DEMO.DEPT MODIFY (
  deptno ANNOTATIONS (ADD PII 'N', ADD Business_Key 'Y'),
  dname  ANNOTATIONS (ADD Description 'Abteilungsname'),
  loc    ANNOTATIONS (ADD Description 'Standort')
);

ALTER TABLE DWH26AI_DEMO.EMP ANNOTATIONS (
  ADD Description 'Alle Mitarbeiter',
  ADD Owner       'DWH'
);

ALTER TABLE DWH26AI_DEMO.EMP MODIFY (
  empno    ANNOTATIONS (ADD PII 'N', ADD Business_Key 'Y'),
  ename    ANNOTATIONS (ADD PII 'Y', ADD Description 'Mitarbeitername'),
  job      ANNOTATIONS (ADD Description 'Jobtitel'),
  mgr      ANNOTATIONS (ADD Description 'Vorgesetzter (EMPNO) hier ist der boss enthalten'),
  hiredate ANNOTATIONS (ADD Description 'Einstellungsdatum'),
  sal      ANNOTATIONS (ADD Description 'Monatsgehalt', ADD Sensitive 'Y'),
  comm     ANNOTATIONS (ADD Description 'Provision'),
  deptno   ANNOTATIONS (ADD Description 'Abteilung (DEPTNO)')
);

-- DIM_KUNDE: Kunden-Dimension (SCD Typ 2)
ALTER TABLE DWH26AI_DEMO.DIM_KUNDE ANNOTATIONS (
  ADD Description  'Kundenstamm, SCD2',
  ADD Owner        'DWH-Core',
  ADD Grain        'kdnr, valid_from',
  ADD SCD_Type     '2',
  ADD Current_Flag 'is_current',
  ADD "Join"       'DIM_KUNDE.KDNR = FACT_ORDERS.CUSTOMER_ID'
);

ALTER TABLE DWH26AI_DEMO.DIM_KUNDE MODIFY (
  kdnr       ANNOTATIONS (ADD Description 'Kundennummer (fachlicher Schluessel)', ADD PII 'N', ADD Business_Key 'Y'),
  kundename  ANNOTATIONS (ADD Description 'Kundenname', ADD PII 'Y', ADD Masking 'HASH'),
  region     ANNOTATIONS (ADD Description 'Vertriebsregion (z.B. DACH, EU-S, EU-N)', ADD PII 'N'),
  valid_from ANNOTATIONS (ADD Description 'Gueltig ab (SCD2-Versionsbeginn)', ADD PII 'N', ADD Business_Key 'Y'),
  valid_to   ANNOTATIONS (ADD Description 'Gueltig bis (SCD2-Versionsende, NULL = aktuell)', ADD PII 'N'),
  is_current ANNOTATIONS (ADD Description 'Aktuelle Version (TRUE/FALSE)', ADD PII 'N')
);

-- FACT_ORDERS: Faktentabelle Bestellungen
ALTER TABLE DWH26AI_DEMO.FACT_ORDERS ANNOTATIONS (
  ADD Description 'Bestellungen (Faktentabelle)',
  ADD Owner       'DWH-Core',
  ADD Type        'Fact',
  ADD Grain       'order_id',
  ADD "Join"      'FACT_ORDERS.CUSTOMER_ID = DIM_KUNDE.KDNR (fuer aktuelle Kunden zusaetzlich DIM_KUNDE.IS_CURRENT = TRUE)'
);

ALTER TABLE DWH26AI_DEMO.FACT_ORDERS MODIFY (
  order_id    ANNOTATIONS (ADD Description 'Bestellnummer (Primaerschluessel)', ADD PII 'N', ADD Business_Key 'Y'),
  customer_id ANNOTATIONS (ADD Description 'Kundennummer (FK auf DIM_KUNDE.KDNR)', ADD PII 'N', ADD References 'DIM_KUNDE.KDNR', ADD "Join" 'DIM_KUNDE.KDNR'),
  order_date  ANNOTATIONS (ADD Description 'Bestelldatum'),
  amount      ANNOTATIONS (ADD Description 'Bestellbetrag', ADD Measure 'Y'),
  status      ANNOTATIONS (ADD Description 'Bestellstatus (OPEN, CLOSED, CANCELLED)')
);

PROMPT
PROMPT === 4. Demodaten einfuegen ============================== 

-- Klassische EMP/DEPT-Demodaten
INSERT INTO DWH26AI_DEMO.DEPT (deptno, dname, loc) VALUES (10, 'ACCOUNTING', 'NEW YORK');
INSERT INTO DWH26AI_DEMO.DEPT (deptno, dname, loc) VALUES (20, 'RESEARCH',   'DALLAS');
INSERT INTO DWH26AI_DEMO.DEPT (deptno, dname, loc) VALUES (30, 'SALES',      'CHICAGO');
INSERT INTO DWH26AI_DEMO.DEPT (deptno, dname, loc) VALUES (40, 'OPERATIONS', 'BOSTON');

INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7369, 'SMITH',  'CLERK',      7902, DATE '1980-12-17',  800, NULL, 20);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7499, 'ALLEN',  'SALESMAN',   7698, DATE '1981-02-20', 1600,  300, 30);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7521, 'WARD',   'SALESMAN',   7698, DATE '1981-02-22', 1250,  500, 30);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7566, 'JONES',  'MANAGER',    7839, DATE '1981-04-02', 2975, NULL, 20);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7654, 'MARTIN', 'SALESMAN',   7698, DATE '1981-09-28', 1250, 1400, 30);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7698, 'BLAKE',  'MANAGER',    7839, DATE '1981-05-01', 2850, NULL, 30);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7782, 'CLARK',  'MANAGER',    7839, DATE '1981-06-09', 2450, NULL, 10);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7788, 'SCOTT',  'ANALYST',    7566, DATE '1987-04-19', 3000, NULL, 20);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7839, 'KING',   'PRESIDENT',  NULL, DATE '1981-11-17', 5000, NULL, 10);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7844, 'TURNER', 'SALESMAN',   7698, DATE '1981-09-08', 1500,    0, 30);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7876, 'ADAMS',  'CLERK',      7788, DATE '1987-05-23', 1100, NULL, 20);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7900, 'JAMES',  'CLERK',      7698, DATE '1981-12-03',  950, NULL, 30);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7902, 'FORD',   'ANALYST',    7566, DATE '1981-12-03', 3000, NULL, 20);
INSERT INTO DWH26AI_DEMO.EMP (empno, ename, job, mgr, hiredate, sal, comm, deptno)
  VALUES (7934, 'MILLER', 'CLERK',      7782, DATE '1982-01-23', 1300, NULL, 10);

 

COMMIT;

PROMPT
PROMPT === 5. Kontrolle: Annotations im Demo-Schema =============
SET PAGESIZE 100
SET LINESIZE 200
COLUMN object_name      FORMAT A15
COLUMN object_type      FORMAT A10
COLUMN column_name      FORMAT A12
COLUMN annotation_name  FORMAT A18
COLUMN annotation_value FORMAT A30

SELECT u.object_type,
       u.object_name,
       u.column_name,
       u.annotation_name,
       u.annotation_value
  FROM all_annotations_usage u
  JOIN all_objects o
    ON o.object_name = u.object_name
   AND o.object_type = u.object_type
 WHERE o.owner = 'DWH26AI_DEMO'
 ORDER BY u.object_name, u.column_name, u.annotation_name;

PROMPT
PROMPT === 6. Kontrolle: FACT_ORDERS mit DIM_KUNDE ==============
COLUMN kundename FORMAT A18
COLUMN status    FORMAT A10

SELECT o.order_id, k.kundename, o.amount, o.status
  FROM DWH26AI_DEMO.FACT_ORDERS o
  JOIN DWH26AI_DEMO.DIM_KUNDE k
    ON k.kdnr = o.customer_id
   AND k.is_current = TRUE
 ORDER BY o.order_id;

PROMPT
PROMPT === 7. Kontrolle: EMP/DEPT ===============================
COLUMN dname        FORMAT A14
COLUMN mitarbeiter  FORMAT 999
COLUMN gehaltssumme FORMAT 99990.00

SELECT d.deptno,
       d.dname,
       COUNT(e.empno) AS mitarbeiter,
       SUM(e.sal)     AS gehaltssumme
  FROM DWH26AI_DEMO.DEPT d
  LEFT JOIN DWH26AI_DEMO.EMP e ON e.deptno = d.deptno
 GROUP BY d.deptno, d.dname
 ORDER BY d.deptno;

PROMPT
PROMPT === 8. Kontrolle: DIM_KUNDE (SCD2) ======================
COLUMN kundename FORMAT A18
COLUMN region    FORMAT A8

SELECT kdnr, kundename, region, valid_from, valid_to, is_current
  FROM DWH26AI_DEMO.DIM_KUNDE
 ORDER BY kdnr, valid_from;

PROMPT
PROMPT === 9. Kontrolle: FACT_ORDERS ===========================
COLUMN status FORMAT A10

SELECT order_id, customer_id, order_date, amount, status
  FROM DWH26AI_DEMO.FACT_ORDERS
 ORDER BY order_id;

PROMPT
PROMPT === 00_create_demo_schema.sql abgeschlossen ===============
EXIT;
