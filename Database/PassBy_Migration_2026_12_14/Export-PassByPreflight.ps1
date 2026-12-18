#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Server,
    [Parameter(Mandatory = $true)][string]$Database,
    [Parameter(Mandatory = $true)][string]$SqlUser,
    [string]$SqlPath,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'MigrationResults'),
    [string]$Label,
    [switch]$TrustServerCertificate,
    [ValidateRange(1, 3600)][int]$CommandTimeout = 300
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Data

if (-not $SqlPath) {
    $SqlPath = Join-Path $PSScriptRoot 'PassBy_Migration_Preflight.sql'
    if (-not (Test-Path -LiteralPath $SqlPath -PathType Leaf)) {
        $SqlPath = Join-Path $PSScriptRoot 'PassBy_Migration_Preflight(1).sql'
    }
}
$SqlPath = (Get-Item -LiteralPath $SqlPath).FullName
$sql = [System.IO.File]::ReadAllText($SqlPath)
# Refuse to execute a different migration stage by accident.
if ($sql -notmatch 'PassBy\s*·\s*1/3') {
    throw 'Expected the Preflight SQL file. The migration itself must be run manually in SSMS.'
}
if ($sql -match '(?im)^\s*GO(?:\s+\d+)?\s*(?:--.*)?$') {
    throw 'This exporter requires a single SQL batch (no GO separators).'
}
if (-not $Label) { $Label = "$Server-$Database" }
$Label = $Label -replace '[^a-zA-Z0-9_.-]', '_'
if (-not $Label) { $Label = 'snapshot' }
$null = New-Item -ItemType Directory -Path $OutputDirectory -Force
$OutputDirectory = (Get-Item -LiteralPath $OutputDirectory).FullName
$stamp = [DateTime]::UtcNow.ToString('yyyy-MM-dd_HH-mm-ss-fff') + 'Z'
$prefix = Join-Path $OutputDirectory "PassBy_Preflight_${Label}_${stamp}"
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-ResultSet {
    param([System.Data.SqlClient.SqlDataReader]$Reader)
    $rows = New-Object 'System.Collections.Generic.List[object]'
    while ($Reader.Read()) {
        $row = [ordered]@{}
        for ($i = 0; $i -lt $Reader.FieldCount; $i++) {
            $value = if ($Reader.IsDBNull($i)) { $null } else { $Reader.GetValue($i) }
            $row[$Reader.GetName($i)] = $value
        }
        $rows.Add($row)
    }
    return ,($rows.ToArray())
}

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '') }
    finally { $sha.Dispose() }
}

$builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
$builder['Data Source'] = $Server
$builder['Initial Catalog'] = $Database
$builder['Encrypt'] = $true
$builder['TrustServerCertificate'] = [bool]$TrustServerCertificate
$builder['Pooling'] = $false
$builder['Connect Timeout'] = 30
$builder['Application Name'] = 'PassBy Migration Preflight Export'

$password = Read-Host "SQL password for $SqlUser" -AsSecureString
$password.MakeReadOnly()
$conn = $null
$cmd = $null
$reader = $null
try {
    $credential = [System.Data.SqlClient.SqlCredential]::new($SqlUser, $password)
    $conn = [System.Data.SqlClient.SqlConnection]::new($builder.get_ConnectionString(), $credential)
    $conn.Open()
    $cmd = $conn.CreateCommand()
    $cmd.CommandText = $sql
    $cmd.CommandTimeout = $CommandTimeout
    $reader = $cmd.ExecuteReader()
    $sets = New-Object 'System.Collections.Generic.List[object]'
    do {
        if ($reader.FieldCount -gt 0) {
            $rows = Read-ResultSet -Reader $reader
            $sets.Add($rows)
        }
    } while ($reader.NextResult())
} finally {
    if ($null -ne $reader) { $reader.Dispose() }
    if ($null -ne $cmd) { $cmd.Dispose() }
    if ($null -ne $conn) { $conn.Dispose() }
    $password.Dispose()
}

if ($sets.Count -ne 1 -or $sets[0].Count -eq 0) {
    throw 'Unexpected preflight result: expected one nonempty result set.'
}
$rows = $sets[0]
foreach ($row in $rows) {
    if (-not $row.Contains('Перевірка') -or -not $row.Contains('Результат') -or
        -not $row.Contains('Пояснення') -or $row['Результат'] -notin @('PASS', 'BLOCK')) {
        throw 'Unexpected preflight columns or status.'
    }
}
$blocked = @($rows | Where-Object { $_['Результат'] -eq 'BLOCK' })
$report = [ordered]@{
    exportedAtUtc = [DateTime]::UtcNow.ToString('o')
    server = $Server
    database = $Database
    checkCount = $rows.Count
    passCount = $rows.Count - $blocked.Count
    blockCount = $blocked.Count
    ready = ($blocked.Count -eq 0)
    checks = @($rows)
}
$out = "$prefix.json"
[System.IO.File]::WriteAllText($out, ($report | ConvertTo-Json -Depth 12), $utf8)
$rows | ForEach-Object { [pscustomobject]$_ } | Format-Table -AutoSize -Wrap
Write-Host "Saved: $out"
if ($blocked.Count -gt 0) {
    Write-Warning "$($blocked.Count) BLOCK check(s). Do not run the migration yet."
} else {
    Write-Host 'All preflight checks returned PASS.'
}
