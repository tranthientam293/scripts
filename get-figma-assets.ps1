param(
    [string]$Source
)

if (-not $Source) {
    Write-Error "Please provide a .fig file path"
    exit
}

$figPath = Resolve-Path $Source
$fileName = [System.IO.Path]::GetFileNameWithoutExtension($figPath)

# --- Paths ---
$baseDir = Split-Path $figPath
$zipPath = Join-Path $baseDir "$fileName.zip"
$extractFolder = Join-Path $baseDir "$fileName"
$outputFolder = Join-Path $extractFolder "output"
$logFile = Join-Path $extractFolder "log.txt"

# --- Step 1: Convert .fig -> .zip ---
Copy-Item $figPath $zipPath -Force

# --- Step 2: Extract zip ---
if (Test-Path $extractFolder) {
    Remove-Item $extractFolder -Recurse -Force
}
Expand-Archive -Path $zipPath -DestinationPath $extractFolder

# --- Step 3: Locate images folder ---
$imagesFolder = Join-Path $extractFolder "images"

if (!(Test-Path $imagesFolder)) {
    Write-Error "No /images folder found in extracted fig"
    exit
}

# --- Step 4: Prepare output (inside filename/images) ---
if (Test-Path $outputFolder) {
    Get-ChildItem -Path $outputFolder -Recurse -Force | Remove-Item -Force -Recurse
} else {
    New-Item -ItemType Directory -Path $outputFolder | Out-Null
}

# --- Counters ---
$success = 0
$failed = 0
$total = 0
$failedFiles = @()

# --- Step 5: Process images ---
Get-ChildItem -Path $imagesFolder -File | ForEach-Object {
    $file = $_
    $total++

    try {
        $bytes = Get-Content -Path $file.FullName -AsByteStream -TotalCount 12
        $ext = ""

        # PNG
        if ($bytes.Length -ge 4 -and
            $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50 -and $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47) {
            $ext = ".png"
        }
        # JPG
        elseif ($bytes.Length -ge 3 -and
            $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8 -and $bytes[2] -eq 0xFF) {
            $ext = ".jpg"
        }
        # WEBP
        elseif ($bytes.Length -ge 12 -and
            $bytes[0] -eq 0x52 -and $bytes[1] -eq 0x49 -and $bytes[2] -eq 0x46 -and $bytes[3] -eq 0x46 -and
            $bytes[8] -eq 0x57 -and $bytes[9] -eq 0x45 -and $bytes[10] -eq 0x42 -and $bytes[11] -eq 0x50) {
            $ext = ".webp"
        }
        # SVG
        elseif ($bytes.Length -ge 1 -and $bytes[0] -eq 0x3C) {
            $content = Get-Content -Path $file.FullName -Raw
            if ($content -match "<svg") {
                $ext = ".svg"
            }
        }

        if ($ext -ne "") {
            $newFileName = "$($file.BaseName)$ext"
            $destination = Join-Path $outputFolder $newFileName

            Copy-Item -Path $file.FullName -Destination $destination -Force
            $success++
        } else {
            throw "Unknown format"
        }
    }
    catch {
        $failed++
        $failedFiles += [PSCustomObject]@{
            FileName = $file.Name
            Reason   = $_.Exception.Message
        }
    }
}

# --- Step 6: Summary ---
$summary = @"
success: $success
failed: $failed
total: $total
"@

Write-Host $summary

if ($failedFiles.Count -gt 0) {
    Write-Host "Failed files:"
    $failedFiles | Format-Table -AutoSize
}

# --- Step 7: Log ---
$logContent = $summary + "`nFailed files:`n"
if ($failedFiles.Count -gt 0) {
    $logContent += ($failedFiles | Format-Table -AutoSize | Out-String)
} else {
    $logContent += "None"
}

$logContent | Out-File -FilePath $logFile -Encoding utf8

# --- Step 8: Open output folder in Explorer ---
if (Test-Path $outputFolder) {
    Start-Process explorer.exe $outputFolder
}
