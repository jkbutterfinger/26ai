# Setup: Docker (Oracle 26ai) ↔ LM Studio (lokales LLM)

Kurze Beschreibung, wie der Oracle-DB-Container im Docker-Netz das lokale LM Studio auf dem Host erreicht.

## Architektur

```text
+---------------------------+         HTTP (OpenAI-kompatibel)         +-----------------------------+
| Docker Container          |  POST /v1/chat/completions               | Host (Linux)                |
| oracle-free (Oracle 26ai) | ---------------------------------------> | LM Studio Server            |
|                           |  http://172.17.0.1:1234                  | bind: 0.0.0.0               |
| UTL_HTTP / PL/SQL         |                                          | Port: 1234/tcp              |
+---------------------------+                                          +-----------------------------+
            |                                                                      ^
            | Docker bridge (docker0)                                              |
            +---------------------- 172.17.0.1 (Host-Gateway) ---------------------+
```

- **Oracle DB** läuft im Container `oracle-free` (PDB: `FREEPDB1`, Listener: `1521/tcp`).
- **LM Studio** läuft nativ auf dem Host und stellt eine OpenAI-kompatible API bereit.
- Das SQL-Skript `01_ai_select_from_annotations.sql` ruft das LLM per `UTL_HTTP` auf.

## Verwendete Ports

| Port | Protokoll | Dienst | Richtung | Zweck |
|---:|:---:|---|---|---|
| `1234` | TCP | LM Studio API | Docker-Container → Host | LLM-Anfragen (`/v1/chat/completions`) |
| `1521` | TCP | Oracle Listener | Client/Host → Container | SQL*Plus / DB-Zugriff (optional, je nach Setup) |

Im Skript konfiguriert (`01_ai_select_from_annotations.sql`):

```sql
DEFINE LLM_HOST = 172.17.0.1
DEFINE LLM_PORT = 1234
-- URL: http://172.17.0.1:1234/v1/chat/completions
```

> `172.17.0.1` ist typischerweise die Gateway-IP des Docker-Default-Bridge-Netzes (`docker0`) auf dem Host.  
> Prüfen mit: `ip addr show docker0` oder `docker network inspect bridge`.

## 1) LM Studio auf dem Host korrekt starten

LM Studio muss **nicht nur auf localhost**, sondern auf allen Interfaces (oder zumindest auf der Docker-Bridge) lauschen:

```bash
lms server start --bind 0.0.0.0 --port 1234
```

Prüfen, ob der Port auf dem Host lauscht:

```bash
ss -ltnp | grep :1234
# erwartet: 0.0.0.0:1234 oder *:1234
```

Kurzer Funktionstest vom Host:

```bash
curl http://127.0.0.1:1234/v1/models
```

## 2) Docker-/Netzwerk-Voraussetzung

Der Container muss den Host über die Bridge-IP erreichen können (Default: `172.17.0.1`).

Prüfen:

```bash
# Docker-Bridge/Gateway anzeigen
docker network inspect bridge --format '{{(index .IPAM.Config 0).Gateway}}'

# Aus dem Oracle-Container heraus testen (falls curl/wget vorhanden)
docker exec -it oracle-free bash -c 'curl -s http://172.17.0.1:1234/v1/models | head'
```

Wenn ein anderes Docker-Netz verwendet wird, muss `LLM_HOST` im SQL-Skript auf das passende Host-Gateway dieses Netzes angepasst werden.

## 3) Oracle-seitige Freigabe (ACL für UTL_HTTP)

Oracle braucht zusätzlich eine **Network ACL**, damit der DB-User (`DWH26AI_DEMO`) per `UTL_HTTP` auf Host/Port zugreifen darf.  
Das ist im Skript bereits enthalten (Teil A in `00_create_demo_schema.sql` / `01_ai_select_from_annotations.sql`):

- `DBMS_NETWORK_ACL_ADMIN.CREATE_ACL(...)`
- `DBMS_NETWORK_ACL_ADMIN.ADD_PRIVILEGE(...)`
- `DBMS_NETWORK_ACL_ADMIN.ASSIGN_ACL(... host => '172.17.0.1', lower_port => 1234, upper_port => 1234 ...)`

Ohne diese ACL schlägt der HTTP-Call aus der DB mit einem ACL-/Netzwerkfehler fehl.

## 4) Lokale Firewall auf dem Host freigeben

Damit Docker-Container Requests an den Host-Port `1234` senden dürfen, muss die **lokale Firewall auf dem Host** eingehende Verbindungen auf `1234/tcp` von der Docker-Bridge zulassen.

**Wichtig:** Freigabe möglichst nur für `docker0` / `172.17.0.0/16` (nicht weltweit), da LM Studio keine Authentifizierung haben muss.

### Variante A: firewalld (häufig auf Fedora/RHEL; auch auf Arch möglich)

```bash
# Nur Docker-Bridge-Zone/Interface erlauben (empfohlen)
sudo firewall-cmd --permanent --zone=trusted --add-interface=docker0
sudo firewall-cmd --reload

# Alternativ: Port nur im passenden Bereich freigeben
sudo firewall-cmd --permanent --zone=trusted --add-port=1234/tcp
sudo firewall-cmd --reload

# Prüfen
sudo firewall-cmd --zone=trusted --list-all
```

### Variante B: UFW

```bash
# Nur vom Docker-Subnetz auf Port 1234 erlauben (empfohlen)
sudo ufw allow in on docker0 to any port 1234 proto tcp
# oder subnet-basiert:
sudo ufw allow from 172.17.0.0/16 to any port 1234 proto tcp

# Prüfen
sudo ufw status verbose
```

### Variante C: nftables (direkt)

```bash
# Beispiel (an lokale Regeln anpassen): eingehend auf docker0 tcp/1234 erlauben
sudo nft add rule inet filter input iifname "docker0" tcp dport 1234 accept

# Prüfen
sudo nft list ruleset | grep -B2 -A6 1234
```

### Variante D: iptables

```bash
# Eingehend vom Docker-Interface auf Port 1234 erlauben
sudo iptables -I INPUT -i docker0 -p tcp --dport 1234 -j ACCEPT

# Prüfen
sudo iptables -S | grep 1234
```

> Hinweis: Die persistente Speicherung hängt von der eingesetzten Firewall-Distribution ab (`firewall-cmd --permanent`, `ufw`, `nft list ruleset > ...`, `iptables-save` etc.).

## 5) Schnelltest (End-to-End)

1. LM Studio läuft auf `0.0.0.0:1234`.
2. Firewall erlaubt Zugriff von `docker0`/`172.17.0.0/16` auf `1234/tcp`.
3. Oracle-ACL (Teil A) wurde ausgeführt.
4. Test aus der DB:

```bash
docker exec -i oracle-free sqlplus -s \
  sys/'<SYS-PASSWORT>'@//localhost:1521/FREEPDB1 as sysdba \
  < 01_ai_select_from_annotations.sql
```

Erwartung: `DBMS_OUTPUT` zeigt ein generiertes `SELECT`-Statement (oder eine klare Fehlermeldung).

## Typische Fehler

| Symptom | Wahrscheinliche Ursache | Lösung |
|---|---|---|
| `ORA-24247` / `ORA-06512` bei `UTL_HTTP` | Netzwerk-ACL fehlt/falsch | Teil A (ACL/Privilege/Assign) als SYS ausführen |
| Connection refused / timeout aus Container | LM Studio bindet nur auf `127.0.0.1` oder Firewall blockt | LM Studio mit `--bind 0.0.0.0` starten; Firewall für `docker0`/`172.17.0.0/16` öffnen |
| Host nicht erreichbar | falsche Gateway-IP | `docker network inspect bridge` prüfen und `LLM_HOST` anpassen |
| LLM antwortet, aber kein SQL | Modell/Prompt/Antwortformat | Modell prüfen (`DEFINE LLM_MODEL`), Response/Fehler in `l_response` loggen |
