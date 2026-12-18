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
    $SqlPath = Join-Path $PSScriptRoot 'PassBy_Migration_Postflight.sql'
    if (-not (Test-Path -LiteralPath $SqlPath -PathType Leaf)) {
        $SqlPath = Join-Path $PSScriptRoot 'PassBy_Migration_Postflight(1).sql'
    }
}
$SqlPath = (Get-Item -LiteralPath $SqlPath).FullName
$sql = [System.IO.File]::ReadAllText($SqlPath)
# Refuse to execute a different migration stage by accident.
if ($sql -notmatch 'PassBy\s*·\s*3/3') {
    throw 'Expected the Postflight SQL file. The migration itself must be run manually in SSMS.'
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
$prefix = Join-Path $OutputDirectory "PassBy_Postflight_${Label}_${stamp}"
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
$builder['Application Name'] = 'PassBy Migration Postflight Export'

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

if ($sets.Count -ne 5 -or $sets[0].Count -ne 1 -or $sets[3].Count -eq 0) {
    throw 'Unexpected postflight result: expected five result sets and one summary row.'
}
$summary = $sets[0][0]
$chunks = $sets[3]
$sb = New-Object System.Text.StringBuilder
$expectedPart = 1
foreach ($row in $chunks) {
    if ([int]$row['part'] -ne $expectedPart -or $null -eq $row['jsonChunk']) {
        throw "Missing or invalid canonical JSON chunk $expectedPart."
    }
    $null = $sb.Append([string]$row['jsonChunk'])
    $expectedPart++
}
$json = $sb.ToString()
$bytes = [System.Text.Encoding]::Unicode.GetBytes($json)
$hash = Get-Sha256Hex -Bytes $bytes
if ($bytes.Length -ne [long]$summary['jsonBytesUTF16LE'] -or
    $hash -ne [string]$summary['jsonSHA256']) {
    throw 'Canonical JSON length or SHA-256 mismatch. No report was saved.'
}
$doc = $json | ConvertFrom-Json
if ($doc.formatVersion -ne 'PassBy.S34.1' -or
    $doc.implementationSHA256 -ne $summary['implementationSHA256'] -or
    $doc.withTimelineSHA256 -ne $summary['withTimelineSHA256'] -or
    [bool]$doc.complete -ne [bool]$summary['complete']) {
    throw 'Canonical JSON and SQL summary do not agree.'
}

# Result sets 2 and 3 are already represented in the canonical document.
# Retain result set 5 separately with its original, unnormalized SQL definitions.
$modules = New-Object 'System.Collections.Generic.List[object]'
foreach ($group in ($sets[4] | Group-Object -Property { $_['moduleName'] })) {
    $first = $group.Group[0]
    $moduleText = New-Object System.Text.StringBuilder
    $part = 1
    foreach ($row in ($group.Group | Sort-Object -Property { [int]$_['part'] })) {
        if ([int]$row['part'] -ne $part -or $null -eq $row['originalTextChunk']) {
            throw "Invalid raw module chunks: $($group.Name)."
        }
        $null = $moduleText.Append([string]$row['originalTextChunk'])
        $part++
    }
    $body = $moduleText.ToString()
    if ((Get-Sha256Hex -Bytes ([System.Text.Encoding]::Unicode.GetBytes($body))) -ne
        [string]$first['rawSHA256']) {
        throw "Raw module SHA-256 mismatch: $($group.Name)."
    }
    $modules.Add([ordered]@{
        moduleName = $first['moduleName']
        rawSHA256 = $first['rawSHA256']
        normalizedSHA256 = $first['normalizedSHA256']
        originalText = $body
    })
}
$extra = [ordered]@{
    exportedAtUtc = [DateTime]::UtcNow.ToString('o')
    server = $Server
    database = $Database
    summary = $summary
    categories = @($sets[1])
    originalModules = @($modules.ToArray())
}
$out = "$prefix.json"
$rawOut = "${prefix}_Details.json"
[System.IO.File]::WriteAllText($out, $json, $utf8)
[System.IO.File]::WriteAllText($rawOut, ($extra | ConvertTo-Json -Depth 20), $utf8)
Write-Host "Canonical JSON: $out"
Write-Host "Additional details: $rawOut"
Write-Host "JSON SHA-256 verified: $hash"
Write-Host "Implementation SHA-256: $($doc.implementationSHA256)"
Write-Host "With timeline SHA-256:  $($doc.withTimelineSHA256)"
Write-Host "Complete: $($doc.complete)"
if (-not $doc.complete) {
    Write-Warning 'The snapshot is incomplete. Inspect ReadIssues; matching hashes are insufficient.'
}
