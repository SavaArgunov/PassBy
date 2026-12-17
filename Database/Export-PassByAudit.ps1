$ErrorActionPreference = "Stop"

# 1. Configuration

$server = "passby-sql.database.windows.net"
$database = "PassBy"
$user = "passby_admin"

$sqlPath = Join-Path $PSScriptRoot "PassBy_Audit_Query.sql"

$timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$outputPath = Join-Path $PSScriptRoot "PassBy_Audit_$timestamp.json"

# 2. Authentication

$password = Read-Host "SQL Server password" -AsSecureString
$password.MakeReadOnly()

$credential = [System.Data.SqlClient.SqlCredential]::new(
    $user,
    $password
)

$connection = [System.Data.SqlClient.SqlConnection]::new()

$connection.ConnectionString = (
    "Server=$server;" +
    "Database=$database;" +
    "Encrypt=True;" +
    "TrustServerCertificate=True;"
)

$connection.Credential = $credential

# 3. Load SQL

$sql = [System.IO.File]::ReadAllText($sqlPath)

$sql = $sql.Replace(
    "IF DB_NAME() <> N'PassBy'",
    "IF DB_NAME() <> N'$database'"
)

$command = $connection.CreateCommand()
$command.CommandText = $sql
$command.CommandTimeout = 300

$resultSets = [System.Collections.Generic.List[object]]::new()
$reader = $null

# 4. Execute and collect results

try {
    Write-Host "Connecting to $database..." -ForegroundColor Cyan

    $connection.Open()
    $reader = $command.ExecuteReader()

    $index = 0

    do {
        if ($reader.FieldCount -eq 0) {
            continue
        }

        $index++

        $columns = @(
            for ($i = 0; $i -lt $reader.FieldCount; $i++) {
                $reader.GetName($i)
            }
        )

        $rows = [System.Collections.Generic.List[object]]::new()

        while ($reader.Read()) {
            $row = [ordered]@{}

            for ($i = 0; $i -lt $reader.FieldCount; $i++) {
                $value = $reader.GetValue($i)

                if ($value -is [System.DBNull]) {
                    $value = $null
                }
                elseif ($value -is [DateTime]) {
                    $value = $value.ToString("o")
                }
                elseif ($value -is [byte[]]) {
                    $value = [Convert]::ToBase64String($value)
                }

                $row[$columns[$i]] = $value
            }

            $rows.Add($row)
        }

        $resultSets.Add([ordered]@{
            resultSet = $index
            rowCount  = $rows.Count
            columns   = $columns
            rows      = $rows.ToArray()
        })

        Write-Host "Result set $index collected." -ForegroundColor Green

    } while ($reader.NextResult())

    # 5. Export

    $audit = [ordered]@{
        server         = $server
        database       = $database
        exportedAtUtc  = [DateTime]::UtcNow.ToString("o")
        resultSetCount = $resultSets.Count
        resultSets     = $resultSets.ToArray()
    }

    $json = $audit | ConvertTo-Json -Depth 15

    [System.IO.File]::WriteAllText(
        $outputPath,
        $json,
        [System.Text.UTF8Encoding]::new($false)
    )

    Write-Host ""
    Write-Host "Audit completed successfully!" -ForegroundColor Green
    Write-Host "Result sets: $($resultSets.Count)"
    Write-Host "Saved to: $outputPath" -ForegroundColor Cyan
}
finally {
    if ($null -ne $reader) {
        $reader.Dispose()
    }

    $command.Dispose()
    $connection.Dispose()
}