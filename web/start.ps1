# Run from the project checkout with the virtual environment in .venv.
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    if (!(Test-Path .env) -or !(Select-String -LiteralPath .env -Pattern '^DB_ADMIN_USER=.+' -Quiet)) {
        Write-Host "Starting the isolated web demo on MySQL port 3317"
        & .\.venv\Scripts\python.exe -m web.demo
        exit $LASTEXITCODE
    }
    $data = Join-Path (Get-Location) '.mysql-demo\data'
    if ((Test-Path -LiteralPath "$data\mysql.ibd") -and
        (Select-String -LiteralPath .env -Pattern '^DB_PORT=3307$' -Quiet) -and
        !(Get-NetTCPConnection -LocalPort 3307 -State Listen -ErrorAction SilentlyContinue)) {
        $arguments = @(
            '--no-defaults', ('--datadir="{0}"' -f $data), '--port=3307',
            '--bind-address=127.0.0.1', '--mysqlx=OFF', '--secure-file-priv=NULL', '--skip-log-bin'
        )
        $server = Start-Process -FilePath mysqld.exe -ArgumentList $arguments -WindowStyle Hidden -PassThru
        for ($attempt = 0; $attempt -lt 45; $attempt++) {
            if (Get-NetTCPConnection -LocalPort 3307 -State Listen -ErrorAction SilentlyContinue) { break }
            if ($server.HasExited) { throw "MySQL failed to start. See the error log in $data." }
            Start-Sleep -Seconds 1
        }
    }
    & .\.venv\Scripts\python.exe -m flask --app web.app run --host 127.0.0.1 --port 5000
} finally {
    Pop-Location
}
