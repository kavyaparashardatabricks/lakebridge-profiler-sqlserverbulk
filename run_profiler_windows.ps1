<#
  Run the Databricks Lakebridge MSSQL profiler across multiple databases.
  One connection per database -> one DuckDB extract per database, under .\profiler_runs\<db>\.

  Prereqs:
    - Databricks CLI installed and authenticated (databricks auth login --host https://<workspace-url>)
    - Python 3.10+ installed and on PATH. NOTE: the Windows python.org installer creates
      only python.exe; the Databricks CLI looks for "python3", so also ensure a python3
      is resolvable (e.g. copy python.exe to python3.exe in the Python install dir).
    - databricks labs install lakebridge   (this step needs Python 3 + auth above)
    - "ODBC Driver 18 for SQL Server" (+ Visual C++ redistributable)

  Run from PowerShell:
    .\run_profiler_windows.ps1
  If script execution is blocked by policy:
    powershell -ExecutionPolicy Bypass -File .\run_profiler_windows.ps1
#>

# ============================ EDIT THESE ============================
$Server     = "your-sql-server.example.com"       # SQL Server host, host\instance, or Azure SQL FQDN
$Port       = 1433                                # SQL Server port (default 1433)
$User       = "profiler_user"                     # SQL Authentication username
$Password   = ""                                  # SQL password; leave "" to be prompted securely at run time
$Databases  = @("db1", "db2", "db3")              # databases to profile (one extract each)
$Driver     = "ODBC Driver 18 for SQL Server"     # installed ODBC driver name (must match exactly)
$TrustCert  = "yes"                               # "yes" for self-signed/dev; "no" for valid certs
$OutputRoot = Join-Path (Get-Location) "profiler_runs"   # where extracts are written
# ===================================================================

# Continue (not Stop): the profiler logs to stderr; piping those records to Out-Host under
# Stop would terminate the loop after the first database.
$ErrorActionPreference = "Continue"

# Password is taken from $Password above. If you'd rather not store it in the file, leave
# $Password blank ("") and the script will prompt for it securely at run time instead.
if ([string]::IsNullOrWhiteSpace($Password)) {
    $SecurePwd = Read-Host "Enter SQL password for $User" -AsSecureString
    $Password  = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                   [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePwd))
}

$CredPath = Join-Path $env:USERPROFILE ".databricks\labs\lakebridge\.credentials.yml"
$CredDir  = Split-Path $CredPath
if (-not (Test-Path $CredDir)) { New-Item -ItemType Directory -Force -Path $CredDir | Out-Null }

foreach ($db in $Databases) {
    Write-Host "########## PROFILING $db ##########" -ForegroundColor Cyan

    # YAML: wrap string values in single quotes; escape any embedded single quote by doubling it.
    $pwdYaml = "'" + ($Password -replace "'", "''") + "'"
    $yaml = @"
mssql:
  auth_type: sql_authentication
  database: $db
  driver: $Driver
  fetch_size: '1000'
  login_timeout: '60'
  password: $pwdYaml
  port: $Port
  server: $Server
  trust_server_certificate: '$TrustCert'
  tz_info: UTC
  user: $User
secret_vault_name: null
secret_vault_type: local
"@
    Set-Content -Path $CredPath -Value $yaml -Encoding UTF8

    $outDir = Join-Path $OutputRoot $db
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null

    # Success is detected by the GROUND TRUTH — whether an extract .db file was written to
    # $outDir — not by parsing the CLI's stderr (fragile across shells) and not by
    # $LASTEXITCODE (the Lakebridge CLI exits 0 even when the pipeline fails).
    if (Test-Path $outDir) { Remove-Item "$outDir\*" -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    databricks labs lakebridge execute-database-profiler --source-tech mssql --output-folder $outDir 2>&1 | Out-Host
    if (Get-ChildItem -Path $outDir -Filter *.db -ErrorAction SilentlyContinue) {
        Write-Host ">> Done: $db" -ForegroundColor Green
    } else {
        Write-Host ">> Profiler FAILED for $db (see errors above)" -ForegroundColor Red
    }
}

Write-Host "============ ALL DONE ============" -ForegroundColor Cyan
Get-ChildItem -Path $OutputRoot -Recurse -Filter *.db | Select-Object FullName
