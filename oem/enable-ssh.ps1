$ErrorActionPreference = 'Continue'
$LogFile = 'C:\OEM\enable-ssh-detailed.log'

function Log($Message) {
    $line = "$(Get-Date -Format o) $Message"
    Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue
}

try {
    Log 'Starting OpenSSH Server setup'

    $capability = Get-WindowsCapability -Online -Name 'OpenSSH.Server*' -ErrorAction Stop | Select-Object -First 1
    if ($capability.State -ne 'Installed') {
        Log "Installing $($capability.Name)"
        Add-WindowsCapability -Online -Name $capability.Name -ErrorAction Stop | Out-Null
    }

    Set-Service -Name sshd -StartupType Automatic -ErrorAction Stop
    Start-Service -Name sshd -ErrorAction SilentlyContinue

    if (-not (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' `
            -DisplayName 'OpenSSH Server (sshd)' `
            -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
    }

    $publicKey = 'C:\OEM\authorized_key.pub'
    if (Test-Path $publicKey) {
        $target = Join-Path $env:ProgramData 'ssh\administrators_authorized_keys'
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Get-Content $publicKey | Where-Object { $_.Trim() -ne '' } | Add-Content $target
        icacls.exe $target /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
        Log "Installed SSH public key into $target"
    } else {
        Log 'No authorized_key.pub found; password authentication remains available'
    }

    Restart-Service sshd -ErrorAction SilentlyContinue
    Log 'OpenSSH Server setup completed'
} catch {
    Log "ERROR: $($_.Exception.Message)"
}
