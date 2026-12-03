param(
    [Parameter(Position=0)]
    [ValidateSet('install','up','down','restart','status','logs','open','ssh','info','keygen')]
    [string]$Command = 'install'
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$EnvFile = Join-Path $Root '.env'
$SshKeyDir = Join-Path $Root 'ssh-keys'
$SshKey = Join-Path $SshKeyDir 'id_ed25519'
$OemKey = Join-Path $Root 'oem\authorized_key.pub'

function Write-Log([string]$Message) { Write-Host "[*] $Message" }
function Write-Warn2([string]$Message) { Write-Warning $Message }
function Read-EnvValue([string]$Name) {
    if (-not (Test-Path $EnvFile)) { return $null }
    $line = Get-Content $EnvFile | Where-Object { $_ -match "^$Name=" } | Select-Object -Last 1
    if ($line) { return $line.Substring($Name.Length + 1) }
    return $null
}

function New-Password {
    $bytes = New-Object byte[] 8
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $hex = ($bytes | ForEach-Object { $_.ToString('x2') }) -join ''
    return "Aa${hex}1"
}

function Ensure-Env {
    if (Test-Path $EnvFile) { return }
    $pass = if ($env:WIN_PASS) { $env:WIN_PASS } else { New-Password }
    $content = @(
        "WINDOWS_VERSION=$(if ($env:WINDOWS_VERSION) { $env:WINDOWS_VERSION } else { '11' })",
        "RAM_SIZE=$(if ($env:RAM_SIZE) { $env:RAM_SIZE } else { '4G' })",
        "CPU_CORES=$(if ($env:CPU_CORES) { $env:CPU_CORES } else { '4' })",
        "DISK_SIZE=$(if ($env:DISK_SIZE) { $env:DISK_SIZE } else { '64G' })",
        "WIN_USER=$(if ($env:WIN_USER) { $env:WIN_USER } else { 'admin' })",
        "WIN_PASS=$pass",
        "WEB_BIND=$(if ($env:WEB_BIND) { $env:WEB_BIND } else { '127.0.0.1' })",
        "WEB_PORT=$(if ($env:WEB_PORT) { $env:WEB_PORT } else { '8006' })",
        "RDP_BIND=$(if ($env:RDP_BIND) { $env:RDP_BIND } else { '127.0.0.1' })",
        "RDP_PORT=$(if ($env:RDP_PORT) { $env:RDP_PORT } else { '3389' })",
        "SSH_BIND=$(if ($env:SSH_BIND) { $env:SSH_BIND } else { '127.0.0.1' })",
        "SSH_PORT=$(if ($env:SSH_PORT) { $env:SSH_PORT } else { '2222' })",
        "SSH_HOST=$(if ($env:SSH_HOST) { $env:SSH_HOST } else { '127.0.0.1' })",
        "LANGUAGE=$(if ($env:LANGUAGE) { $env:LANGUAGE } else { 'en-US' })",
        "REGION=$(if ($env:REGION) { $env:REGION } else { 'en-US' })",
        "KEYBOARD=$(if ($env:KEYBOARD) { $env:KEYBOARD } else { 'en-US' })",
        "KVM=$(if ($env:KVM) { $env:KVM } else { 'Y' })",
        "NETWORK=$(if ($env:NETWORK) { $env:NETWORK } else { 'Y' })",
        "USER_PORTS=$(if ($env:USER_PORTS) { $env:USER_PORTS } else { '22' })",
        "AUDIO=$(if ($env:AUDIO) { $env:AUDIO } else { 'N' })",
        "GPU=$(if ($env:GPU) { $env:GPU } else { 'N' })",
        "GPU_TYPE=$(if ($env:GPU_TYPE) { $env:GPU_TYPE } else { 'auto' })",
        "VGA=$(if ($env:VGA) { $env:VGA } else { 'virtio' })",
        "RENDERNODE=$(if ($env:RENDERNODE) { $env:RENDERNODE } else { '' })",
        "VRAM_SIZE=$(if ($env:VRAM_SIZE) { $env:VRAM_SIZE } else { '4G' })",
        "VGPU=$(if ($env:VGPU) { $env:VGPU } else { 'auto' })",
        "DEBUG_GPU=$(if ($env:DEBUG_GPU) { $env:DEBUG_GPU } else { 'N' })"
    )
    Set-Content -Path $EnvFile -Value $content -Encoding ASCII
    Write-Log "Created $EnvFile"
}

function Ensure-Key {
    New-Item -ItemType Directory -Force -Path $SshKeyDir | Out-Null
    if (-not (Test-Path $SshKey)) {
        $sshKeygen = Get-Command ssh-keygen -ErrorAction SilentlyContinue
        if ($sshKeygen) {
            & ssh-keygen -t ed25519 -N '""' -C windows-virtual-novnc -f $SshKey | Out-Null
            Write-Log "Created SSH key $SshKey"
        } else {
            Write-Warn2 'ssh-keygen not found; only password authentication will be available.'
            return
        }
    }
    if (Test-Path "$SshKey.pub") {
        Copy-Item "$SshKey.pub" $OemKey -Force
    }
}

function Nvidia-Requested {
    $gpuType = if ($env:GPU_TYPE) { $env:GPU_TYPE } else { Read-EnvValue 'GPU_TYPE' }
    if (-not $gpuType) { $gpuType = 'auto' }
    switch -Regex ($gpuType.ToLowerInvariant()) {
        '^(nvidia|rtx|gtx)$' { return $true }
        '^(amd|radeon|intel)$' { return $false }
    }
    try {
        return [bool](Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.Name -match 'NVIDIA|RTX|GTX' })
    } catch {
        return $false
    }
}

function Compose-Args {
    $baseArgs = @('compose','--env-file',$EnvFile,'-f',(Join-Path $Root 'docker-compose.yml'))
    $kvm = Read-EnvValue 'KVM'
    if (-not $kvm) { $kvm = 'Y' }
    if ($kvm.ToUpperInvariant() -eq 'Y') {
        $baseArgs += @('-f',(Join-Path $Root 'docker-compose.kvm.yml'))
    }
    $gpu = if ($env:GPU) { $env:GPU } else { Read-EnvValue 'GPU' }
    if ($gpu -and $gpu.ToUpperInvariant() -eq 'Y') {
        $baseArgs += @('-f',(Join-Path $Root 'docker-compose.gpu.yml'))
        if (Nvidia-Requested) {
            $baseArgs += @('-f',(Join-Path $Root 'docker-compose.nvidia.yml'))
        }
    }
    return $baseArgs
}

function Invoke-Compose([string[]]$ComposeArgs) {
    $all = @(Compose-Args) + $ComposeArgs
    & docker @all
    if ($LASTEXITCODE -ne 0) { throw "docker compose failed with exit code $LASTEXITCODE" }
}

function Assert-Docker {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw 'Docker CLI not found. Install Docker Desktop for Windows 11.'
    }
    docker compose version | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Docker Compose plugin not found.' }
}

function Show-Info {
    $webBind = Read-EnvValue WEB_BIND; if (-not $webBind) { $webBind = '127.0.0.1' }
    $webPort = Read-EnvValue WEB_PORT; if (-not $webPort) { $webPort = '8006' }
    $rdpPort = Read-EnvValue RDP_PORT; if (-not $rdpPort) { $rdpPort = '3389' }
    $sshPort = Read-EnvValue SSH_PORT; if (-not $sshPort) { $sshPort = '2222' }
    $sshHost = Read-EnvValue SSH_HOST; if (-not $sshHost) { $sshHost = '127.0.0.1' }
    $user = Read-EnvValue WIN_USER; if (-not $user) { $user = 'admin' }
    $pass = Read-EnvValue WIN_PASS
    $hostPart = if ($webBind -eq '0.0.0.0') { '127.0.0.1' } else { $webBind }

    Write-Host "`nAccess:"
    Write-Host "  noVNC/web: http://$hostPart`:$webPort"
    Write-Host "  RDP:       $hostPart`:$rdpPort"
    Write-Host "  SSH:       ssh -i $SshKey -p $sshPort $user@$sshHost"
    Write-Host "  Username:  $user"
    Write-Host "  Password:  $pass"
}

function Start-Vm {
    Ensure-Env
    Ensure-Key
    New-Item -ItemType Directory -Force -Path (Join-Path $Root 'storage') | Out-Null
    Write-Log 'Starting Windows VM. Windows 11 host requires nested virtualization.'
    $gpu = if ($env:GPU) { $env:GPU } else { Read-EnvValue 'GPU' }
    if ($gpu -and $gpu.ToUpperInvariant() -eq 'Y') {
        Write-Warn2 'GPU acceleration is experimental and normally requires a Linux host with /dev/dri; Docker Desktop on Windows may not expose a compatible render node.'
    }
    Invoke-Compose @('pull')
    Invoke-Compose @('up','-d')
}

switch ($Command) {
    'install' { Assert-Docker; Start-Vm; Show-Info }
    'up' { Assert-Docker; Start-Vm; Show-Info }
    'down' { Assert-Docker; Ensure-Env; Invoke-Compose @('down') }
    'restart' { Assert-Docker; Ensure-Env; Invoke-Compose @('restart') }
    'status' { Assert-Docker; Ensure-Env; Invoke-Compose @('ps') }
    'logs' { Assert-Docker; Ensure-Env; Invoke-Compose @('logs','-f','windows') }
    'open' { Ensure-Env; $p=Read-EnvValue WEB_PORT; if (-not $p) {$p='8006'}; Start-Process "http://127.0.0.1:$p" }
    'ssh' { Ensure-Env; Ensure-Key; $p=Read-EnvValue SSH_PORT; $u=Read-EnvValue WIN_USER; $h=Read-EnvValue SSH_HOST; if (-not $p){$p='2222'}; if (-not $u){$u='admin'}; if (-not $h){$h='127.0.0.1'}; & ssh -i $SshKey -p $p "$u@$h" }
    'info' { Show-Info }
    'keygen' { Ensure-Key }
}
