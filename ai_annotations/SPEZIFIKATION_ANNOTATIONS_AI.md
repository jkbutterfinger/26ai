# Spezifikation: Oracle 26ai – Annotations & AI Anwendung

## Metadaten

| Feld | Wert |
|------|------|
| **Thema** | Oracle 26ai: Annotations & AI Anwendung |
| **Zielgruppe** | Senior Oracle-Entwickler im Data-Warehouse-Umfeld |
| **Sprache** | Deutsch |
| **Erstelldatum** | 02. Dezember 2026 |
| **Version** | 1.0 |
| **Autor** | DWH-Engineering |
| **Folien** | 15 |

## Lieferobjekte

| Datei | Format | Inhalt |
|-------|--------|--------|
| `Oracle_26ai_Annotations_AI.pptx` | PowerPoint, 16:9 | Präsentation zu Schema Annotations und AI-Integration |
| `SPEZIFIKATION_ANNOTATIONS_AI.md` | Markdown | Diese Spezifikation |

## Didaktisches Prinzip

- Jeder Fachabschnitt stellt **alte Syntax bzw. bisheriges Vorgehen** und **neues Vorgehen (26ai)** in zwei Spalten gegenüber.
- Vergleichsfolien enthalten zusätzlich **DWH-Relevanz** und **Hinweis** (Einsatzgrenzen, Fallstricke).
- Beispiele sind SQL-Ausschnitte aus dem DWH-Alltag; illustrative Generierungen sind als solche gekennzeichnet.
- **Praktischer Use Case** mit Scott-Tiger-Schema zur Demonstration der AI-Nutzung.

## Design

| Element | Festlegung |
|---------|------------|
| Primärfarbe | Oracle-Rot `#F80000` |
| Sekundärfarbe | Dunkelrot `#B00000` (Titelfolie) |
| Textfarbe | `#1A1A1A`, Sekundärtext `#6B6B6B` |
| Codeblock | dunkel `#1E1E1E` mit Syntax-Highlighting |
| Schrift | Arial (Text), Consolas (Code) |
| Code-Größe | automatisch aus Zeilenlänge und -anzahl (7,5–10,5 pt) |
| Folienformat | 16:9, 10 × 5,625 Zoll |

## Praktischer Use Case: Select AI mit Annotations

### 1. Vorbereitung: Scott-Tiger-Schema

Wir verwenden das klassische **Scott/Tiger-Schema** mit folgenden Tabellen:
- `EMP`: Angestellte mit Spalten `ENAME`, `JOB`, `MGR`, `HIREDATE`, `SAL`, `COMM`, `DEPTNO`
- `DEPT`: Abteilungen mit Spalten `DEPTNO`, `DNAME`, `LOC`
- `SALGRADE`: Gehaltsstufen

### 2. Annotierte Tabellen erstellen

```sql
-- Abteilungen mit Annotationen
CREATE TABLE dept (
  deptno NUMBER(2) PRIMARY KEY,
  dname  VARCHAR2(14),
  loc    VARCHAR2(13)
) ANNOTATIONS (
  ADD Description 'Abteilungstabelle',
  ADD Owner       'HR-Core',
  ADD Grain       'deparment_id'
);

-- Angestellte mit Annotationen
CREATE TABLE emp (
  empno    NUMBER(4) PRIMARY KEY,
  ename    VARCHAR2(10),
  job      VARCHAR2(9),
  mgr      NUMBER(4),
  hiredate DATE,
  sal      NUMBER(7,2),
  comm     NUMBER(7,2),
  deptno   NUMBER(2) REFERENCES dept(deptno)
) ANNOTATIONS (
  ADD Description 'Angestelltenstamm',
  ADD Owner       'HR-Core',
  ADD Grain       'emp_id, hire_date'
);

-- Spalten mit Annotationen
ALTER TABLE emp MODIFY (
  ename ANNOTATIONS (ADD Description 'Vollständiger Name', ADD PII 'N'),
  job   ANNOTATIONS (ADD Description 'Beruf', ADD Business_Key 'Y'),
  sal   ANNOTATIONS (ADD Description 'Gehalt', ADD Currency 'EUR'),
  deptno ANNOTATIONS (ADD Description 'Abteilungsnummer', ADD Business_Key 'Y')
);

ALTER TABLE dept MODIFY (
  dname ANNOTATIONS (ADD Description 'Abteilungsname', ADD Business_Key 'Y'),
  loc   ANNOTATIONS (ADD Description 'Standort', ADD Business_Key 'Y')
);
```

### 3. Select AI Profil anlegen

```sql
-- Profil mit allen Metadaten für AI
BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE (
    profile_name => 'dwh_ai_profile',
    attributes   => '{
      "provider": "oci",
      "credential_name": "AI_CRED",
      "comments": "true",
      "constraints": "true",
      "annotations": "true"
    }'
  );
END;
/
```

### 4. AI-Fragen und Ergebnisse

**Fragenkatalog für Testfall:**

| Frage | Erläuterung | Entsprechende Abfrage oder AI-Feedback |
|-------|-------------|-------------------------------------|
| "Wie viele Angestellte gibt es pro Abteilung?" | Gruppenzählung | `SELECT d.dname, COUNT(*) FROM emp e JOIN dept d ON e.deptno = d.deptno GROUP BY d.dname` |
| "Welche Abteilungen haben Angestellte mit Gehalt über 2000?" | Filter mit aggregativer Bedingung | `SELECT d.dname FROM emp e JOIN dept d ON e.deptno = d.deptno WHERE e.sal > 2000 GROUP BY d.dname` |
| "Gib mir die Angestellten mit den höchsten Gehältern in jeder Abteilung" | Max-Gehalt pro Abteilung | `SELECT d.dname, e.ename, e.sal FROM emp e JOIN dept d ON e.deptno = d.deptno WHERE e.sal = (SELECT MAX(sal) FROM emp WHERE deptno = d.deptno)` |
| "Welche Abteilungen liegen in NEW YORK?" | Filter auf Standort | `SELECT dname FROM dept WHERE loc = 'NEW YORK'` |
| "Wie viele Angestellte haben keinen Bonus?" | Unterscheidung NULL | `SELECT COUNT(*) FROM emp WHERE comm IS NULL OR comm = 0` |

### 5. Test mit DBMS_CLOUD_AI.GENERATE

```sql
-- Testfrage mit Änderung auf modifiziertes Schema
DECLARE
  v_sql CLOB;
BEGIN
  v_sql := DBMS_CLOUD_AI.GENERATE(
    prompt => 'Gib mir die Angestellten mit den höchsten Gehältern in jeder Abteilung',
    profile_name => 'dwh_ai_profile',
    action => 'showsql'
  );
  DBMS_OUTPUT.PUT_LINE('Generierte SQL: ' || v_sql);
END;
/

-- Beispiel-Output (vergleichbar mit beispielhaftem SQL):
-- SELECT d.dname, e.ename, e.sal FROM emp e JOIN dept d ON e.deptno = d.deptno 
-- WHERE e.sal = (SELECT MAX(sal) FROM emp WHERE deptno = d.deptno)
```

### 6. Auswirkung der Annotationen

Ein Modell mit aktivierten Annotations (im Profil) lässt folgende Unterschiede erkennen:

| Komponente | Ohne Annotations | Mit Annotations |
|------------|------------------|------------------|
| Prompt Text | `"Angestellte mit höchsten Gehältern in jeder Abteilung"` | `"So wie es in der Tabelle emp und dept strukturiert ist"` |
| Generierte SQL | `... JOIN emp e, dept d ON ...` | `... JOIN emp e JOIN dept d ON ... WHERE e.sal = ...` |
| Klarheit der Beziehungen | Bordellähnliche Collation | Strukturierte Join-Logik basierend auf `Grain` und `Business_Key` |
| Deutlichkeit des Abfragegrammars | Zwei Interpretationen oftmals | Fehlergefahr reduziert durch Constraints |

## Inhalt je Abschnitt (gemäß Präsentation)

### 1. Was Annotations sind und warum sie zählen

*Schema-Anpassungen für Governance & Katalogsysteme*

**ALT** — ein Freitext pro Objekt
```sql
COMMENT ON TABLE dim_kunde IS
  'Kundenstamm, SCD2, Stand 2026';

COMMENT ON COLUMN dim_kunde.kdnr IS
  'Kundennummer, kein PII';
```

**NEU** — benannte Paare, mehrere pro Objekt
```sql
ALTER TABLE dim_kunde ANNOTATIONS (
  ADD Description 'Kundenstamm, SCD2',
  ADD Owner       'DWH-Core',
  ADD Grain       'kdnr, valid_from');

ALTER TABLE dim_kunde MODIFY (
  kdnr ANNOTATIONS (
    ADD PII  'N',
    ADD Business_Key 'Y'));
```

> **DWH-Relevanz**: Klassifikation wird maschinenlesbar — Grundlage für Katalog-Sync, Maskierung, Datenqualität und Select AI-Kontext.

> **Hinweis**: Kommentare bleiben gültig und werden weiter genutzt; Annotations ergänzen sie.

---

### 2. Kommentar vs. Annotation

*Wichtige Unterschiede in Syntax und Nutzen*

**ALT** — Ein freier Text pro Objekt
```sql
COMMENT ON TABLE emp IS
  'Namen der Angestellten';

COMMENT ON COLUMN emp.ename IS
  'Der Name des Mitarbeiters';
```

**NEU** — Benannte Name-Wert-Paare
```sql
ALTER TABLE emp ANNOTATIONS (
  ADD Description 'Angestelltenstamm',
  ADD Owner 'HR-Core'
);

ALTER TABLE emp MODIFY (
  ename ANNOTATIONS (
    ADD Description 'Vollständiger Name',
    ADD PII 'N'
  )
);
```

> **DWH-Relevanz**: Annotations sind systematisch strukturiert — speziell für Select AI nutzbar.

> **Hinweis**: Beide Methoden können parallel genutzt werden.

---

### 3. Schema Installation mit Annotations und Example-Pipeline

*Praktischer Beispielaufruf für Testmitarbeiter*

Erstelle Tabellen und annotiere sie:

```sql
-- 1. Abteilungstabelle mit Annotationen
CREATE TABLE dept (
  deptno NUMBER(2) PRIMARY KEY,
  dname VARCHAR2(14),
  loc VARCHAR2(13)
) ANNOTATIONS (
  ADD Description 'Abteilungstabelle',
  ADD Owner       'HR-Core',
  ADD Grain       'deptno'
);

-- 2. Angestellte mit Meta-Informationen
CREATE TABLE emp (
  empno    NUMBER(4) PRIMARY KEY,
  ename    VARCHAR2(10),
  job      VARCHAR2(9),
  mgr      NUMBER(4),
  hiredate DATE,
  sal      NUMBER(7,2),
  comm     NUMBER(7,2),
  deptno   NUMBER(2) REFERENCES dept(deptno)
) ANNOTATIONS (
  ADD Description 'Angestelltenstamm',
  ADD Owner       'HR-Core'
);

-- 3. Spalten mit PII- und Business-Key-Information
ALTER TABLE emp MODIFY (
  ename ANNOTATIONS (ADD Description 'Vollständiger Name', ADD PII 'N'),
  job   ANNOTATIONS (ADD Description 'Beruf', ADD Business_Key 'Y'),
  sal   ANNOTATIONS (ADD Description 'Gehalt', ADD Currency 'EUR')
);
```

> **DWH-Relevanz**: Moderne Annotated-Schemata sind sofort nutzbar mit Select AI.

> **Hinweis**: Anliegen des Entwicklers ist sichere Datenanbindung.

---

### 4. Profil mit aktivierten Metadaten

*AI-Integration einfach umsetzen*

**Alt** — Minimalprofil
```sql
BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'ai_test_profile',
    attributes => '{
      "provider": "oci",
      "credential_name": "AI_CRED"
    }');
END;
/
```

**Neu** — Profil mit Annotations
```sql
BEGIN
  DBMS_CLOUD_AI.CREATE_PROFILE(
    profile_name => 'ai_test_profile',
    attributes => '{
      "provider": "oci",
      "credential_name": "AI_CRED",
      "comments": "true",
      "constraints": "true",
      "annotations": "true"
    }');
END;
/
```

> **DWH-Relevanz**: Mit dieser Konfiguration kann das Modell mehrere Metadatenquellen verstehen.

> **Hinweis**: Konvention ist nicht verpflichtend.

---

### 5. Select AI Test-Funktionen

*Endgültiger Ausprobierfall für die API*

Die Funktion zum Testen:

```sql
DECLARE
  v_sql CLOB;
BEGIN
  v_sql := DBMS_CLOUD_AI.GENERATE(
    prompt => 'Wie viele Angestellte gibt es pro Abteilung?',
    profile_name => 'ai_test_profile',
    action => 'showsql'
  );
  DBMS_OUTPUT.PUT_LINE('SQL: ' || v_sql);
END;
/
```

> **DWH-Relevanz**: Könnte die Menge aller Jobs automatisieren.

> **Hinweis**: Ergebnistyp sollte innerhalb der Werten verbleiben.

---

### 6. Wirkung im Prompt

*Ein Vergleich von übergeben und gewünscht*

**ALT** (Ohne Annotations):
- Prompt: _"Gib mir alle IT-Mitarbeiter"_
- SQL: _"SELECT * FROM emp WHERE job LIKE '%IT%' OR... "_ (falsche Nummerierung)

**NEU** (Mit Annotations):
- Prompt: _"Gib mir alle IT-Mitarbeiter"_
- SQL: _"SELECT e.ename FROM emp e JOIN dept d ON e.deptno = d.deptno WHERE d.dname = 'IT'"_ (komplette Struktur)

> **DWH-Relevanz**: Vollständig strukturierte Datenapi sollte Ideale klassenmäßig infizieren.

> **Hinweis**: Testen auf SQL-Ergebnis und Ressourcenverschwendung ist eine primäre Maßnahme.

---

## Quellen (fachliche Prüfung)

- Oracle Docs: Schema Annotations und `USER_ANNOTATIONS_USAGE`
- Oracle Base: Enhancements in Oracle Database 26ai, SQL Einstellungen
- Oracle Blog: Select AI mit Annotations
- Oracle Docs: Data Use Case Domains
- Oracle Docs: SQL Features Guide 26ai
- Scott/Tiger Schema Beispiele: Oracle Dokumentation

## Dateien im Verzeichnis

| Datei | Zweck |
|-------|-------|
| `Oracle_26ai_Annotations_AI.pptx` | Lieferobjekt: PowerPoint-Präsentation |
| `SPEZIFIKATION_ANNOTATIONS_AI.md` | Spezifikation (generiert) |
| `deck.js` | gemeinsame Layout-Engine (16:9) |
| `content-annotations.js` | Inhaltsquelle der Präsentation |
| `build_annotations.js` | Generator der PowerPoint |
| `build_spec.js` | Generator der Spezifikation |
| `spec.js` | gemeinsame Hilfsfunktion |

Verzeichnis: `/home/user1/work/26ai/`