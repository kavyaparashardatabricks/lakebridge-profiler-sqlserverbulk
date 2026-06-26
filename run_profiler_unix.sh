#!/usr/bin/env bash
#
#  Run the Databricks Lakebridge MSSQL profiler across multiple databases.
#  One connection per database -> one DuckDB extract per database, under ./profiler_runs/<db>/.
#
#  Prereqs:
#    - Databricks CLI installed and authenticated (databricks auth login --host https://<workspace-url>)
#    - Python 3.10+ installed and on PATH (the Databricks CLI looks for "python3").
#    - databricks labs install lakebridge   (this step needs Python 3 + auth above)
#    - "ODBC Driver 18 for SQL Server" (msodbcsql18) installed and registered in odbcinst.
#
#  Usage:
#    ./run_profiler_unix.sh                 # profiles the DATABASES list configured below
#    ./run_profiler_unix.sh db1 db2 db3     # profiles only the named databases (overrides the list)
#
set -uo pipefail   # NOT -e: the Lakebridge CLI logs to stderr and one DB failing must not abort the loop

# ============================ EDIT THESE ============================
SERVER="your-sql-server.example.com"        # SQL Server host or Azure SQL FQDN
PORT=1433                                    # SQL Server port (default 1433)
USER="profiler_user"                         # SQL Authentication username
PASSWORD=""                                  # SQL password; leave "" to be prompted securely at run time
DATABASES=(db1 db2 db3)                       # databases to profile (one extract each)
DRIVER="ODBC Driver 18 for SQL Server"       # installed ODBC driver name (must match exactly)
TRUST_CERT="yes"                             # "yes" for self-signed/dev; "no" for valid certs
OUTPUT_ROOT="$(pwd)/profiler_runs"           # where extracts are written
# ===================================================================

# CLI args override the configured DATABASES list.
DBS=("$@"); [ ${#DBS[@]} -eq 0 ] && DBS=("${DATABASES[@]}")

# Password is taken from PASSWORD above. If blank, prompt securely at run time.
if [ -z "${PASSWORD}" ]; then
  read -rs -p "Enter SQL password for ${USER}: " PASSWORD
  echo
fi

CRED="${HOME}/.databricks/labs/lakebridge/.credentials.yml"
mkdir -p "$(dirname "$CRED")"

# YAML: wrap the password in single quotes; escape any embedded single quote by doubling it.
PWD_YAML="'$(printf '%s' "$PASSWORD" | sed "s/'/''/g")'"

for db in "${DBS[@]}"; do
  echo "########## PROFILING ${db} ##########"

  cat > "$CRED" <<YAML
mssql:
  auth_type: sql_authentication
  database: ${db}
  driver: ${DRIVER}
  fetch_size: '1000'
  login_timeout: '60'
  password: ${PWD_YAML}
  port: ${PORT}
  server: ${SERVER}
  trust_server_certificate: '${TRUST_CERT}'
  tz_info: UTC
  user: ${USER}
secret_vault_name: null
secret_vault_type: local
YAML
  chmod 600 "$CRED"

  # Success is detected by the GROUND TRUTH — whether an extract .db file was written to
  # the output dir — not by parsing the CLI's stderr and not by exit code (the Lakebridge
  # CLI exits 0 even when the pipeline fails). Clear the dir first so the check is clean.
  outDir="${OUTPUT_ROOT}/${db}"
  rm -rf "$outDir"; mkdir -p "$outDir"
  databricks labs lakebridge execute-database-profiler --source-tech mssql --output-folder "$outDir" 2>&1 || true
  if compgen -G "${outDir}/*.db" > /dev/null; then
    echo ">> Done: ${db}"
  else
    echo ">> Profiler FAILED for ${db} (see errors above)"
  fi
done

echo "============ ALL DONE ============"
find "$OUTPUT_ROOT" -name '*.db' 2>/dev/null
