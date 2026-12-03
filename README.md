# windows-virtual-novnc

Windows virtual machine in Docker with a web/noVNC console, RDP, and SSH access.

This repository uses the [`dockurr/windows`](https://github.com/dockur/windows) image: Windows is automatically downloaded, installed, and started in QEMU inside a container. The project scripts add:

- web/noVNC access on port `8006`;
- RDP on port `3389`;
- OpenSSH Server inside Windows on forwarded port `2222`;
- automatic Windows password and SSH key generation;
- launchers for Linux, Windows 11, macOS, and OpenBSD.

## Quick start

On Unix hosts, use automatic platform detection:

```bash
chmod +x install.sh scripts/*.sh
./install.sh
```

On a Windows host, use `scripts\install-windows.ps1`. Platform-specific instructions and limitations are below.

### Linux / Kali Linux

```bash
git clone https://github.com/XERCompany/windows-virtual-novnc.git
cd windows-virtual-novnc
chmod +x scripts/*.sh
./scripts/install-linux.sh
```

After startup:

```bash
./scripts/wvn.sh info
./scripts/wvn.sh logs
./scripts/wvn.sh ssh
```

### Windows 11 host

Docker Desktop or Podman Desktop on Windows 11 with nested virtualization enabled is required.

```powershell
git clone https://github.com/XERCompany/windows-virtual-novnc.git
cd windows-virtual-novnc
.\scripts\install-windows.ps1 install
```

Useful commands:

```powershell
.\scripts\install-windows.ps1 logs
.\scripts\install-windows.ps1 ssh
.\scripts\install-windows.ps1 info
```

### macOS

Docker Desktop on macOS does not provide KVM to containers. The launcher therefore enables `KVM=N`, an experimental software-emulation mode that is approximately 10 times slower than KVM.

```bash
chmod +x scripts/*.sh
./scripts/install-macos.sh
```

For practical use on macOS, prefer a remote Linux/KVM host and SSH tunnels.

### OpenBSD

OpenBSD does not have a native Docker daemon, so the project runs on a remote Linux host with KVM:

```sh
REMOTE_HOST=user@linux-host sh scripts/install-openbsd.sh
```

The script synchronizes the project to the remote host through SSH using rsync or tar, then runs `./scripts/wvn.sh install` there.

## VM access

Defaults:

| Service | Address |
|---|---|
| noVNC/web console | `http://127.0.0.1:8006` |
| RDP | `127.0.0.1:3389` |
| SSH | `ssh -i ssh-keys/id_ed25519 -p 2222 admin@127.0.0.1` |

The Windows password is generated on first startup and stored in `.env` with mode `600`. Show all connection details with:

```bash
./scripts/wvn.sh info
```

## How SSH is enabled in Windows

During unattended installation, `dockurr/windows` copies the `oem/` directory to `C:\OEM` and runs `install.bat`. That script:

1. installs the `OpenSSH.Server` Windows capability;
2. enables and starts the `sshd` service;
3. creates a firewall rule for TCP/22;
4. adds `oem/authorized_key.pub` to `C:\ProgramData\ssh\administrators_authorized_keys`.

Important: `authorized_key.pub` must exist before the first Windows installation. The launcher creates it automatically. If Windows was already installed before a new key was added, the new key is not installed automatically; use the password or recreate the VM disk.

## Remote access

By default, noVNC, RDP, and SSH are bound to `127.0.0.1`. This is the safe configuration. For remote access, prefer an SSH tunnel:

```bash
ssh -L 8006:127.0.0.1:8006 \
    -L 3389:127.0.0.1:3389 \
    -L 2222:127.0.0.1:2222 \
    user@docker-host
```

Then open locally:

```text
http://127.0.0.1:8006
```

You can expose the services on the LAN:

```bash
WEB_BIND=0.0.0.0 RDP_BIND=0.0.0.0 SSH_BIND=0.0.0.0 ./scripts/install-linux.sh
```

Do not do this on an untrusted network without a firewall or VPN: the web console has no separate authentication, and RDP/SSH become network-accessible.

## Configuration

Variables can be passed during the first startup or changed later in `.env`:

```bash
WINDOWS_VERSION=11 \
RAM_SIZE=8G \
CPU_CORES=6 \
DISK_SIZE=100G \
WEB_PORT=8006 \
RDP_PORT=3389 \
SSH_PORT=2222 \
./scripts/install-linux.sh
```

| Variable | Purpose | Default |
|---|---|---:|
| `WINDOWS_VERSION` | Windows version (`11`, `10`, `ltsc11`, `ltsc10`, `2022`, `2019`, etc.) | `11` |
| `RAM_SIZE` | VM memory | `4G` |
| `CPU_CORES` | vCPU count | `4` |
| `DISK_SIZE` | Disk size | `64G` |
| `WIN_USER` | Windows username | `admin` |
| `KVM` | Hardware acceleration | `Y` on Linux/Windows, `N` on macOS/OpenBSD |
| `NETWORK` | QEMU network mode; user-mode fallback is used if NAT fails | `Y` |
| `USER_PORTS` | Internal ports forwarded to the guest; SSH is enabled as `22` | `22` |

VM data is stored in `storage/`. Deleting this directory deletes the installed Windows system.

## GPU acceleration: Vulkan, NVIDIA RTX/GTX, AMD Radeon

GPU acceleration is experimental and uses the host GPU through Vulkan. It is **not** VFIO/PCI passthrough: the physical RTX/GTX/Radeon device is not moved into the Windows guest. Instead, `dockurr/windows` uses QEMU hardware rendering with the host Vulkan driver.

Supported host GPU paths:

| GPU | Requirements |
|---|---|
| NVIDIA RTX/GTX | Proprietary NVIDIA driver 570.86 or newer, `nvidia-drm` modeset enabled, NVIDIA Container Toolkit, Vulkan ICD visible in Docker |
| AMD Radeon | AMDGPU kernel driver, Mesa RADV Vulkan driver, `/dev/dri` render node |
| Intel | Recent Intel GPU, Mesa ANV Vulkan driver, `/dev/dri` render node |

Additional requirements for the default VirtIO/Venus mode:

- Linux x86_64 host;
- Linux kernel 6.13 or newer for virtio-gpu host blobs;
- `/dev/kvm` for practical performance;
- `/dev/dri` with a usable `renderD*` node;
- Vulkan support on the host GPU.

Enable GPU acceleration at first startup:

```bash
GPU=Y GPU_TYPE=auto ./scripts/install-linux.sh
```

Or force a vendor/family:

```bash
GPU=Y GPU_TYPE=nvidia ./scripts/install-linux.sh   # NVIDIA, RTX, GTX
GPU=Y GPU_TYPE=amd ./scripts/install-linux.sh      # AMD Radeon
GPU=Y GPU_TYPE=intel ./scripts/install-linux.sh    # Intel
```

Accepted `GPU_TYPE` values are `auto`, `nvidia`, `rtx`, `gtx`, `amd`, `radeon`, and `intel`. The launcher adds `docker-compose.gpu.yml` when `GPU=Y`; for NVIDIA it also adds `docker-compose.nvidia.yml` so Docker uses NVIDIA Container Toolkit.

Useful GPU settings:

```bash
GPU=Y \
GPU_TYPE=nvidia \
VGA=virtio \
VRAM_SIZE=4G \
RENDERNODE=/dev/dri/renderD128 \
./scripts/install-linux.sh
```

| Variable | Purpose | Default |
|---|---|---:|
| `GPU` | Enable hardware rendering | `N` |
| `GPU_TYPE` | GPU vendor/family used by the launcher | `auto` |
| `VGA` | QEMU display adapter: `virtio` for Venus or `vmvga` for the VMware/DXVK path | `virtio` |
| `RENDERNODE` | Optional explicit DRM render node | auto-detect |
| `VRAM_SIZE` | VirtIO GPU memory budget; power-of-two size | `4G` |
| `VGPU` | Optional VMVGA vGPU profile; `auto` means no explicit profile | `auto` |
| `DEBUG_GPU` | Enable verbose GPU debugging | `N` |

### VMVGA/DXVK mode

The default `VGA=virtio` mode uses VirtIO GPU with Venus/Vulkan. An alternative experimental mode is VMware SVGA (`vmvga`), which uses DXVK translation to host Vulkan:

```bash
GPU=Y VGA=vmvga ./scripts/install-linux.sh
```

VMVGA mode requires Vulkan 1.3 or newer. If startup fails, run with `DEBUG_GPU=Y` and inspect `./scripts/wvn.sh logs`.

GPU acceleration is currently practical only on a Linux host. Docker Desktop on macOS and Windows does not expose the same Linux `/dev/dri`/Vulkan device model. OpenBSD should use the remote Linux host launcher.

## Supported host platforms

| Host | Status | Notes |
|---|---|---|
| Linux x86_64 | Full support | Docker and `/dev/kvm` required |
| Kali Linux | Full support | Primary repository scenario |
| Windows 11 x64 | Supported upstream | Docker Desktop/Podman Desktop + nested virtualization |
| Windows 10 | Not supported upstream | Docker Desktop does not provide KVM to containers |
| macOS | Experimental | `KVM=N` only, very slow; a remote Linux host is recommended |
| OpenBSD | Through a remote Linux host | No native Docker daemon |

## Security and licensing

- `.env`, `storage/`, `ssh-keys/`, and `oem/authorized_key.pub` are not committed.
- Do not expose web/noVNC without network protection.
- The SSH key is generated without a passphrase for automation; keep `ssh-keys/` private.
- Windows requires an appropriate license/activation. Automatic download and installation do not replace a Microsoft license.

## Management

```bash
./scripts/wvn.sh up        # start
./scripts/wvn.sh down      # stop
./scripts/wvn.sh restart   # restart
./scripts/wvn.sh status    # status
./scripts/wvn.sh logs      # logs
./scripts/wvn.sh open      # open noVNC
./scripts/wvn.sh ssh       # SSH into Windows
./scripts/wvn.sh info      # addresses and credentials
```
