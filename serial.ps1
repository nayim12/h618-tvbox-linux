# Live serial console for the TV box (COM13, 115200 8N1). Ctrl-C to quit.
# - Everything received is shown here and appended to bootlog-live.txt.
# - Keys you type are sent to the box.
# - Lines written to serial-cmd.txt (by Claude) are sent to the box, then the file is emptied.
param([string]$Port = 'COM13', [int]$Baud = 115200)

$log   = Join-Path $PSScriptRoot 'bootlog-live.txt'
$inbox = Join-Path $PSScriptRoot 'serial-cmd.txt'
Set-Content -Path $inbox -Value '' -NoNewline

$p = New-Object System.IO.Ports.SerialPort $Port, $Baud, 'None', 8, 'One'
$p.Encoding = [System.Text.Encoding]::GetEncoding(28591)
$p.Open()
"`n===== capture started $(Get-Date -Format s) =====`n" | Add-Content -Path $log -NoNewline
Write-Host "Listening on $Port @ $Baud. Ctrl-C to stop." -ForegroundColor Green
try {
    while ($true) {
        $d = $p.ReadExisting()
        if ($d) {
            [Console]::Write($d)
            Add-Content -Path $log -Value $d -NoNewline
        }
        while ([Console]::KeyAvailable) {
            $k = [Console]::ReadKey($true)
            if ($k.Key -eq 'Enter') { $p.Write("`r") } elseif ($k.KeyChar) { $p.Write([string]$k.KeyChar) }
        }
        $cmd = $null
        try { $cmd = [IO.File]::ReadAllText($inbox) } catch { }
        if ($cmd) {
            [IO.File]::WriteAllText($inbox, '')
            foreach ($line in ($cmd -replace "`r", '' -split "`n")) {
                if ($line -eq '') { continue }
                if ($line -eq '<ENTER>') { $p.Write("`r") } elseif ($line -eq '<CTRL-C>') { $p.Write([string][char]3) } else { $p.Write($line + "`r") }
                Start-Sleep -Milliseconds 150
            }
        }
        Start-Sleep -Milliseconds 30
    }
} finally {
    $p.Close()
    Write-Host "`nPort closed." -ForegroundColor Yellow
}
