<#
.SYNOPSIS
  Refreshes the local copy of the dev database.

.DESCRIPTION
  1. Starts db-tunnel (real dev DB on localhost:5433) if it is not running.
  2. Takes a read-only pg_dump of swapdevdb through the tunnel into dev-dump\swapdevdb.dump.
     The previous dump is kept as dev-dump\swapdevdb.previous.dump until the new one succeeds.
  3. With -Restore: drops and recreates swapdevdb in the local postgres service (dfs-local-db,
     localhost:5434), restores the dump, then runs every *.sql file in after-restore\ in name order
     (for local changes the dev database does not have).
  4. Restarts IMS (dfs-incentive-management) if it is running, so its Flyway migrations
     recreate the tables the dev database does not have yet, such as the agent incentive tables.

  The dev database is only ever read. Writes go to the local dfs-local-db container only.

.EXAMPLE
  .\refresh-dev-dump.ps1            # new dump only
  .\refresh-dev-dump.ps1 -Restore   # new dump, then reload the local database
  .\refresh-dev-dump.ps1 -RestoreOnly   # reload the local database from the existing dump
#>
[CmdletBinding()]
param(
    [switch]$Restore,
    [switch]$RestoreOnly
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$here        = $PSScriptRoot
$composeDir  = Split-Path $here -Parent
$dumpDir     = Join-Path $here 'dev-dump'
$afterDir    = Join-Path $here 'after-restore'
$dumpFile    = Join-Path $dumpDir 'swapdevdb.dump'
$newFile     = Join-Path $dumpDir 'swapdevdb.new.dump'
$prevFile    = Join-Path $dumpDir 'swapdevdb.previous.dump'

$db          = 'swapdevdb'
$user        = 'client_user'
$envFile     = Join-Path $composeDir '.env'
$password    = $env:DB_PASSWORD
if (-not $password -and (Test-Path $envFile)) {
    $line = Get-Content $envFile | Where-Object { $_ -match '^\s*DB_PASSWORD\s*=' } | Select-Object -First 1
    if ($line) { $password = ($line -split '=', 2)[1].Trim().Trim('"').Trim("'") }
}
if (-not $password) { throw "DB_PASSWORD is not set. Copy .env.example to .env and fill it in." }
$image       = 'postgres:16'          # must be >= the dev server major version (16)
$tunnelPort  = 5433                    # db-tunnel -> real dev DB
$localName   = 'dfs-local-db'               # compose postgres service -> local copy

function Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Fail($msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

function Invoke-Native([scriptblock]$cmd, [string]$what) {
    & $cmd
    if ($LASTEXITCODE -ne 0) { Fail "$what failed (exit $LASTEXITCODE)." }
}

function Test-Running($name) {
    $state = docker inspect -f '{{.State.Running}}' $name 2>$null
    return $LASTEXITCODE -eq 0 -and $state -eq 'true'
}

New-Item -ItemType Directory -Force -Path $dumpDir | Out-Null

# ---------------------------------------------------------------- dump
if (-not $RestoreOnly) {
    if (-not (Test-Running 'dfs-dev-db-tunnel')) {
        Step 'Starting db-tunnel'
        Invoke-Native { docker compose --project-directory $composeDir up -d db-tunnel } 'Starting db-tunnel'
    }

    Step "Waiting for the dev DB on localhost:$tunnelPort"
    $ready = $false
    for ($i = 0; $i -lt 20; $i++) {
        docker run --rm $image pg_isready -h host.docker.internal -p $tunnelPort -U $user -d $db *> $null
        if ($LASTEXITCODE -eq 0) { $ready = $true; break }
        Start-Sleep -Seconds 3
    }
    if (-not $ready) { Fail "The dev DB is not reachable through the tunnel on port $tunnelPort." }

    # The SSH tunnel can drop mid-dump; retry once. A failed attempt never replaces the current dump.
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $maxAttempts = 2
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        Step "Dumping the dev DB (read-only, a few minutes), attempt $attempt of $maxAttempts"
        Remove-Item $newFile -ErrorAction SilentlyContinue
        docker run --rm -e "PGPASSWORD=$password" -v "${dumpDir}:/dump" $image `
            pg_dump -h host.docker.internal -p $tunnelPort -U $user -d $db `
            -Fc -Z 6 --no-owner --no-privileges -f /dump/swapdevdb.new.dump
        if ($LASTEXITCODE -eq 0) { break }
        Remove-Item $newFile -ErrorAction SilentlyContinue
        if ($attempt -eq $maxAttempts) {
            Fail "pg_dump failed $maxAttempts times. The previous dump is unchanged. Check that db-tunnel is still running."
        }
        Write-Host "pg_dump failed (exit $LASTEXITCODE); retrying in 10s" -ForegroundColor Yellow
        if (-not (Test-Running 'dfs-dev-db-tunnel')) {
            docker compose --project-directory $composeDir up -d db-tunnel | Out-Null
        }
        Start-Sleep -Seconds 10
    }

    if (-not (Test-Path $newFile) -or (Get-Item $newFile).Length -eq 0) { Fail 'pg_dump produced no file.' }
    if (Test-Path $dumpFile) { Move-Item $dumpFile $prevFile -Force }
    Move-Item $newFile $dumpFile -Force
    $mb = [math]::Round((Get-Item $dumpFile).Length / 1MB, 1)
    Write-Host "Dump saved: $dumpFile ($mb MB, $([int]$sw.Elapsed.TotalSeconds)s)" -ForegroundColor Green
}

if (-not ($Restore -or $RestoreOnly)) { exit 0 }

# ---------------------------------------------------------------- restore
if (-not (Test-Path $dumpFile)) { Fail "No dump file at $dumpFile. Run without -RestoreOnly first." }

if (-not (Test-Running $localName)) {
    Step 'Starting the local postgres service'
    Invoke-Native { docker compose --project-directory $composeDir up -d postgres } 'Starting postgres'
}
$ready = $false
for ($i = 0; $i -lt 20; $i++) {
    docker exec $localName pg_isready -U $user -d postgres *> $null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    Start-Sleep -Seconds 2
}
if (-not $ready) { Fail "Local postgres ($localName) is not ready." }

Step "Recreating $db in the local container $localName (services using it are disconnected)"
Invoke-Native { docker exec $localName psql -U $user -d postgres -v ON_ERROR_STOP=1 -q -c "DROP DATABASE IF EXISTS $db WITH (FORCE);" -c "CREATE DATABASE $db OWNER $user;" } 'Recreating the database'

Step 'Restoring the dump'
$sw = [Diagnostics.Stopwatch]::StartNew()
Invoke-Native { docker cp $dumpFile "${localName}:/tmp/swapdevdb.dump" } 'Copying the dump into the container'
docker exec $localName pg_restore -U $user -d $db --no-owner --no-privileges -j 4 /tmp/swapdevdb.dump
$restoreExit = $LASTEXITCODE
docker exec $localName rm -f /tmp/swapdevdb.dump | Out-Null
if ($restoreExit -ne 0) { Fail "pg_restore reported errors (exit $restoreExit). See the output above." }
Write-Host "Restored in $([int]$sw.Elapsed.TotalSeconds)s" -ForegroundColor Green

if (Test-Path $afterDir) {
    foreach ($sql in Get-ChildItem $afterDir -Filter '*.sql' | Sort-Object Name) {
        Step "Applying after-restore\$($sql.Name)"
        Invoke-Native { Get-Content $sql.FullName -Raw | docker exec -i $localName psql -U $user -d $db -v ON_ERROR_STOP=1 -q } "Applying $($sql.Name)"
    }
}

$check = docker exec $localName psql -U $user -d $db -tAc "select (select count(*) from information_schema.tables where table_schema like 'dfs%' and table_type='BASE TABLE')||' tables, '||(select count(*) from dfs_usermgmt.t_um_user_info)||' users, '||(select count(*) from dfs_walletmgmt.t_wm_transaction_logs)||' transactions'"
Write-Host "Local $db ready on localhost:5434: $check" -ForegroundColor Green

$ims = 'dfs-incentive-management'
if ((docker ps --filter "name=^$ims$" --format '{{.Names}}') -eq $ims) {
    Step "Restarting $ims so Flyway applies its migrations to the restored database"
    Invoke-Native { docker restart $ims } "Restarting $ims"
    Write-Host "$ims restarted. Its tables appear once it is healthy (about a minute)." -ForegroundColor Green
} else {
    Write-Host "$ims is not running. Its Flyway migrations will run the next time it starts." -ForegroundColor Yellow
}
