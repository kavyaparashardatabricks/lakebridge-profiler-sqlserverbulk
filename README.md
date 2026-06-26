# Lakebridge MSSQL Bulk Profiler

These scripts run the **Databricks Lakebridge profiler** across several SQL Server databases in
one go. SQL Server connections are single-database, so each script connects **once per database**
and writes **one DuckDB extract per database** under `profiler_runs/<db>/`.

| Platform | Script |
|---|---|
| Windows | `run_profiler_windows.ps1` |
| Linux / macOS | `run_profiler_unix.sh` |

Both scripts are functionally identical — same config block, same credential handling, and the
same reliable success check (a run "succeeds" only if an extract `.db` file is actually written).

---

## 1. Prerequisites (install once, in this order)

| # | Prerequisite | Windows | Linux / macOS |
|---|---|---|---|
| 1 | **Databricks CLI** (authenticated) | Install the CLI, then `databricks auth login --host https://<your-workspace-url>` | Same |
| 2 | **Python 3.10+** on PATH | Install from python.org. **Important:** the Windows installer creates only `python.exe`; the Databricks CLI looks for **`python3`**, so also create one — e.g. copy `python.exe` to `python3.exe` in the Python install folder. | Usually already present; `python3 --version` should work. |
| 3 | **Lakebridge** | `databricks labs install lakebridge` (needs #1 and #2 first) | Same |
| 4 | **ODBC Driver 18 for SQL Server** | https://go.microsoft.com/fwlink/?linkid=2358430 (+ Visual C++ Redistributable: https://aka.ms/vs/17/release/vc_redist.x64.exe) | macOS: `brew install msodbcsql18` (Microsoft tap). Debian/Ubuntu: install `msodbcsql18` from the Microsoft apt repo. RHEL: from the Microsoft yum repo. |

Verify before running:

**Windows (PowerShell)**
```powershell
databricks --version                                   # CLI present
python3 --version                                      # Python 3 resolvable
databricks labs installed                              # lists "lakebridge"
Get-OdbcDriver | Select-Object -ExpandProperty Name    # shows "ODBC Driver 18 for SQL Server"
```

**Linux / macOS (bash)**
```bash
databricks --version                                   # CLI present
python3 --version                                      # Python 3 resolvable
databricks labs installed                              # lists "lakebridge"
odbcinst -q -d                                         # shows "[ODBC Driver 18 for SQL Server]"
```

---

## 2. Fill in the placeholders (the `EDIT THESE` block at the top of the script)

**Windows (`run_profiler_windows.ps1`)**
```powershell
$Server     = "your-sql-server.example.com"       # SQL Server host, host\instance, or Azure SQL FQDN
$Port       = 1433                                # SQL Server port (default 1433)
$User       = "profiler_user"                     # SQL Authentication username
$Password   = ""                                  # leave "" to be prompted securely at run time
$Databases  = @("db1", "db2", "db3")              # databases to profile (one extract each)
$Driver     = "ODBC Driver 18 for SQL Server"     # installed ODBC driver name (must match exactly)
$TrustCert  = "yes"                               # "yes" for self-signed/dev; "no" for valid certs
$OutputRoot = Join-Path (Get-Location) "profiler_runs"
```

**Linux / macOS (`run_profiler_unix.sh`)**
```bash
SERVER="your-sql-server.example.com"
PORT=1433
USER="profiler_user"
PASSWORD=""                                  # leave "" to be prompted securely at run time
DATABASES=(db1 db2 db3)
DRIVER="ODBC Driver 18 for SQL Server"
TRUST_CERT="yes"
OUTPUT_ROOT="$(pwd)/profiler_runs"
```

| Placeholder | What to enter | Example |
|---|---|---|
| `Server` | Fully-qualified SQL Server name. On-prem: `HOST` or `HOST\INSTANCE`. Azure SQL: the `*.database.windows.net` FQDN. | `"sqlprod01"` / `"sqlprod01\SQL2019"` / `"acme.database.windows.net"` |
| `Port` | TCP port the server listens on. Leave `1433` unless changed. | `1433` |
| `User` | SQL Authentication login (username/password). **Azure AD / MFA is not supported** by the ODBC profiler connection. | `"profiler_user"` |
| `Password` | That login's password. Leave **blank** (`""`) to be prompted securely at run time (recommended — keeps it out of the file). If typed directly in PowerShell and it contains a `"`, use a single-quoted string instead (`'p@ss"word'`). | (leave blank) |
| `Databases` | The databases to profile. One extract is produced per database. PowerShell: `@("Sales","CRM")`. Bash: `(Sales CRM)` — or pass them as CLI args. | `Sales`, `CRM`, `Finance` |
| `Driver` | Must **exactly** match an installed ODBC driver name (see the verify step). Use `"ODBC Driver 17 for SQL Server"` if only 17 is installed. | `"ODBC Driver 18 for SQL Server"` |
| `TrustCert` | `"no"` for servers with a valid TLS certificate (e.g. Azure SQL). `"yes"` only for self-signed/dev servers. | `"no"` |
| `OutputRoot` | Folder where extracts are written. Default = `profiler_runs` under wherever you run the script. Usually leave as-is. | (leave default) |

---

## 3. Run it

**Windows** — from PowerShell, in the folder containing the script:
```powershell
.\run_profiler_windows.ps1
```
If script execution is blocked by policy (no system change needed):
```powershell
powershell -ExecutionPolicy Bypass -File .\run_profiler_windows.ps1
```

**Linux / macOS** — from the folder containing the script:
```bash
chmod +x run_profiler_unix.sh
./run_profiler_unix.sh                 # uses the DATABASES list in the script
./run_profiler_unix.sh Sales CRM       # or override with specific databases
```

Either way it profiles each database in turn, printing `>> Done: <db>` or
`>> Profiler FAILED for <db>`, and finishes with a list of the `.db` files produced.

---

## 4. Output

```
profiler_runs/
  Sales/profiler_extract_mssql_<ver>_<date>.db
  CRM/profiler_extract_mssql_<ver>_<date>.db
  Finance/profiler_extract_mssql_<ver>_<date>.db
```

Each `.db` is a DuckDB file with the profiler tables (`tables`, `columns`, `table_sizes`,
`query_stats`, etc.) for that database. Note: every extract's `databases` table lists all
databases on the server, but the detailed schema/metadata is only for the **connected** database —
so you need all the per-DB extracts for full coverage.

---

## 5. Notes & troubleshooting

- **Success is detected by whether an extract `.db` file was actually written**, not by exit code
  or log text — so the `>> Done` / `>> FAILED` line is reliable. (The Lakebridge CLI exits 0 even
  when the pipeline fails.)
- The script writes credentials to the Lakebridge standard local store, overwritten on each
  database:
  - Windows: `%USERPROFILE%\.databricks\labs\lakebridge\.credentials.yml`
  - Linux/macOS: `~/.databricks/labs/lakebridge/.credentials.yml` (created `chmod 600`)
  This file is **plaintext**. Prefer leaving `Password` blank so it's prompted at run time, and
  treat the credentials file accordingly.
- SQL permissions for the profiler login (per database **and**, on Azure SQL, in `master`):
  `VIEW DATABASE STATE`, `VIEW DEFINITION`, `SELECT ON SCHEMA::INFORMATION_SCHEMA`. A server admin
  login already has these.
- `IM002 ... no default driver` = the ODBC driver named in `Driver` isn't installed or the name
  doesn't match exactly (check the verify step in section 1).
- A login timeout means the machine can't reach the server (network/firewall) or the name/port is
  wrong. On Azure SQL, make sure the server firewall allows your current public IP.
- If your SQL is **serverless / auto-pausing** (some Azure SQL tiers), the first connection to an
  idle database can take ~30–60s to resume and may time out; just re-run for that database. A
  normal always-on SQL Server doesn't have this.
