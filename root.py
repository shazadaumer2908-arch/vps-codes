#!/usr/bin/env python3
"""
INSANE HOST - Python PRoot VPS Manager
- No apt/sudo required
- No third-party Python packages
- Stores all files beside this script
- Supports x86_64 Linux hosts

Powered by INSANE HOST
"""

import copy
import getpass
import json
import os
import platform
import posixpath
import random
import re
import shutil
import subprocess
import sys
import tarfile
import time
import urllib.request
from pathlib import Path

VERSION = "1.3.0"
HOME = Path(__file__).resolve().parent
BIN_DIR = HOME / "bin"
VPS_DIR = HOME / "instances"
DOWNLOAD_DIR = HOME / "downloads"
CONFIG_FILE = HOME / "config.json"
PROOT = BIN_DIR / "proot"

ARCH = platform.machine().lower()
PROOT_URL = "https://proot.gitlab.io/proot/bin/proot"

# Ubuntu root tarballs are official cloud-image root filesystems.
# Debian rootfs archives are published by debuerreotype.
# Alpine publishes a minimal root filesystem tarball.
OS_LIST = {
    "1": {
        "name": "Ubuntu 24.04 LTS",
        "id": "ubuntu-24.04",
        "url": "https://cloud-images.ubuntu.com/releases/server/server/24.04/release/ubuntu-24.04-server-cloudimg-amd64-root.tar.xz",
        "compression": "xz",
    },
    "2": {
        "name": "Ubuntu 22.04 LTS",
        "id": "ubuntu-22.04",
        "url": "https://cloud-images.ubuntu.com/releases/releases/22.04/release/ubuntu-22.04-server-cloudimg-amd64-root.tar.xz",
        "compression": "xz",
    },
    "3": {
        "name": "Debian 12 Bookworm",
        "id": "debian-12",
        "url": "https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/bookworm/rootfs.tar.xz",
        "compression": "xz",
    },
    "4": {
        "name": "Debian 13 Trixie",
        "id": "debian-13",
        "url": "https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/trixie/rootfs.tar.xz",
        "compression": "xz",
    },
    "5": {
        "name": "Alpine Linux",
        "id": "alpine",
        "url": "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/alpine-minirootfs-latest-x86_64.tar.gz",
        "compression": "gz",
    },
}

DEFAULT_RESOLV = "nameserver 1.1.1.1\nnameserver 8.8.8.8\nnameserver 8.8.4.4\n"


# ----------------------------------------------------------------------
#  INSANE HOST branding + fire theme
# ----------------------------------------------------------------------
COLOR = (
    (sys.stdout.isatty() or bool(os.environ.get("FORCE_COLOR")))
    and not os.environ.get("NO_COLOR")
    and os.environ.get("TERM", "") != "dumb"
)
RESET = "\033[0m"
BOLD = "\033[1m"
WIDTH = 78

# dark red -> red -> orange -> yellow -> pale yellow
FIRE = [52, 88, 124, 160, 196, 202, 208, 214, 220, 226, 227, 229]

ART = [
    r"  ___ _   _ ____    _    _   _ _____   _   _  ___  ____ _____",
    r" |_ _| \ | / ___|  / \  | \ | | ____| | | | |/ _ \/ ___|_   _|",
    r"  | ||  \| \___ \ / _ \ |  \| |  _|   | |_| | | | \___ \ | |",
    r"  | || |\  |___) / ___ \| |\  | |___  |  _  | |_| |___) || |",
    r" |___|_| \_|____/_/   \_\_| \_|_____| |_| |_|\___/|____/ |_|"
]
ART_COLORS = [10, 9, 8, 7, 6]  # gold at the top -> deep orange at the bottom


def fg(code):
    return f"\033[38;5;{code}m"


def paint(text, code, bold=False):
    if not COLOR:
        return text
    return f"{BOLD if bold else ''}{fg(code)}{text}{RESET}"


def fire_rule(char="═", width=WIDTH):
    """A horizontal line that glows: hot in the middle, ember-red at the edges."""
    if not COLOR:
        return char * width
    out = []
    for i in range(width):
        pos = 1 - abs((i / (width - 1)) * 2 - 1)
        idx = 4 + int(pos * (len(FIRE) - 5))
        out.append(f"{fg(FIRE[idx])}{char}")
    return BOLD + "".join(out) + RESET


def box(title):
    print()
    print(fire_rule("═"))
    print(paint(title.center(WIDTH), FIRE[10], True))
    print(fire_rule("═"))
    print()


def ask(prompt):
    print(paint(prompt, FIRE[9], True), end="", flush=True)
    return input()


def pause():
    print()
    ask("Press ENTER to continue...")


def clear_screen():
    if COLOR:
        sys.stdout.write("\033[2J\033[H")
        sys.stdout.flush()


def _fire_rows(heat, width, height):
    """Advance the flame simulation one step and return the rendered rows."""
    top = len(FIRE) - 1
    for y in range(height - 1):
        for x in range(width):
            decay = random.randint(0, 3)
            nx = min(max(x - decay + 1, 0), width - 1)
            heat[y][nx] = max(heat[y + 1][x] - decay, 0)
    heat[height - 1] = [top] * width

    rows = []
    for y in range(height):
        row = []
        for x in range(width):
            h = heat[y][x]
            if h < 2:
                row.append(" ")
            else:
                ch = "░" if h < 4 else "▒" if h < 7 else "▓" if h < 9 else "█"
                row.append(f"{fg(FIRE[h])}{ch}")
        rows.append(" " + "".join(row) + RESET)
    return rows


def _art_rows(flicker):
    rows = []
    for i, line in enumerate(ART):
        idx = ART_COLORS[i]
        if flicker:
            idx = min(max(idx + random.choice((-1, 0, 0, 1)), 0), len(FIRE) - 1)
        rows.append(f"{BOLD}{fg(FIRE[idx])}{line}{RESET}")
    return rows


def _powered_line(frame=0):
    code = FIRE[10] if frame % 2 == 0 else FIRE[8]
    return paint("                    💫 POWERED BY : INSANE HOST ✨", code, True)


def fire_banner(animated):
    """INSANE HOST logo sitting in animated flames."""
    if not COLOR:
        for line in ART:
            print(line)
        print()
        print("                    💫 POWERED BY : INSANE HOST ✨")
        return

    if not animated:
        for row in _art_rows(False):
            print(row)
        print()
        print(_powered_line())
        return

    width = max(len(line) for line in ART)
    height = 6
    heat = [[0] * width for _ in range(height)]
    heat[height - 1] = [len(FIRE) - 1] * width
    total = height + len(ART) + 2

    sys.stdout.write("\033[?25l")
    try:
        for frame in range(34):
            lines = _fire_rows(heat, width, height)
            lines += _art_rows(True)
            lines += ["", _powered_line(frame)]
            if frame:
                sys.stdout.write(f"\033[{total}A")
            sys.stdout.write("\n".join(l + "\033[K" for l in lines) + "\n")
            sys.stdout.flush()
            time.sleep(0.06)
    finally:
        sys.stdout.write("\033[?25h")
        sys.stdout.flush()


def boot_sequence():
    print(paint("Boot Sequence", FIRE[9], True))
    print(fire_rule("─"))

    for i in range(50):
        idx = 3 + int(i / 49 * 8)
        print(paint("█", FIRE[idx]), end="", flush=True)
        if COLOR:
            time.sleep(0.015)
    print(" " + paint("100%", FIRE[10], True) + "\n")

    count = len(load_config().get("instances", {}))
    supported = ARCH in ("x86_64", "amd64")
    checks = [
        ("Loading PRoot Engine", "ONLINE" if PROOT.exists() else "AUTO-INSTALL", True),
        ("Detecting Host Architecture", ARCH.upper(), supported),
        ("Initializing RootFS Manager", "READY", True),
        ("Loading Storage Manager", "READY", True),
        ("Preparing Download Engine", "READY", True),
        ("Scanning Existing VPS", f"{count} FOUND", True),
        ("Loading Configuration", "DONE", True),
    ]
    for label, status, ok in checks:
        mark = paint("✔", FIRE[9], True) if ok else paint("✘", FIRE[4], True)
        dots = "." * max(2, 40 - len(label))
        print(f"{mark} {label}{dots} " + paint(status, FIRE[10] if ok else FIRE[4], True))
        if COLOR:
            time.sleep(0.05)
    print()


def host_info():
    try:
        user = getpass.getuser()
    except Exception:
        user = os.environ.get("USER", "unknown")
    rows = [
        ("Hostname", platform.node() or "unknown"),
        ("User", user),
        ("Kernel", platform.release()),
        ("Architecture", ARCH),
        ("Date", time.strftime("%d %b %Y")),
        ("Time", time.strftime("%I:%M:%S %p")),
    ]
    print(fire_rule("─"))
    for label, value in rows:
        print(f"{paint(' ' + label.ljust(13), FIRE[8], True)} : {value}")
    print(fire_rule("─"))


def banner(animated=False):
    fire_banner(animated)
    print()
    print(fire_rule("═"))
    print(paint("                     PROFESSIONAL VPS CONTROL CENTER", FIRE[11], True))
    print(paint("                  Powered by PRoot • Python • RootFS • Linux", FIRE[8]))
    print()
    if animated:
        boot_sequence()
    host_info()
    print()
    print(paint(f"                  INSANE HOST VPS MANAGER v{VERSION}", FIRE[9], True))
    print(paint("               Enterprise Virtualization Platform", FIRE[7]))


def show_header(animated=False):
    clear_screen()
    banner(animated)


def print_menu():
    print()
    items = [
        ("1", "Install New VPS"),
        ("2", "Enter VPS"),
        ("3", "List VPS"),
        ("4", "Delete VPS"),
        ("5", "Exit"),
    ]
    for key, label in items:
        print(f" {paint('[' + key + ']', FIRE[9], True)} {label}")
    print(fire_rule("═"))
    print(paint("            🔥 Powered By INSANE HOST 🔥", FIRE[8], True))
    print()


def goodbye():
    print()
    print(fire_rule("═"))
    print(paint("Thanks for using INSANE HOST VPS MANAGER".center(WIDTH), FIRE[10], True))
    print(paint("💫 POWERED BY : INSANE HOST ✨".center(WIDTH - 2), FIRE[8], True))
    print(fire_rule("═"))
    print()


def initialize():
    for directory in (BIN_DIR, VPS_DIR, DOWNLOAD_DIR):
        directory.mkdir(parents=True, exist_ok=True)

    if not CONFIG_FILE.exists():
        save_config({"version": VERSION, "instances": {}})


def load_config():
    try:
        data = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise ValueError("config root must be an object")
        if not isinstance(data.get("instances"), dict):
            data["instances"] = {}
        data["version"] = VERSION
        return data
    except (OSError, json.JSONDecodeError, ValueError):
        return {"version": VERSION, "instances": {}}


def save_config(data):
    temp = CONFIG_FILE.with_suffix(".json.tmp")
    temp.write_text(json.dumps(data, indent=4), encoding="utf-8")
    temp.replace(CONFIG_FILE)


def download(url, destination, retries=3):
    destination = Path(destination)
    temporary = destination.with_name(destination.name + ".part")
    request_headers = {"User-Agent": "INSANE-HOST-PRoot-VPS-Manager/1.3"}

    last_error = None
    for attempt in range(1, retries + 1):
        try:
            print(f"\nDownloading (attempt {attempt}/{retries}):\n{url}")
            request = urllib.request.Request(url, headers=request_headers)
            with urllib.request.urlopen(request, timeout=60) as response:
                total = int(response.headers.get("Content-Length", "0"))
                received = 0

                with temporary.open("wb") as output:
                    while True:
                        chunk = response.read(1024 * 1024)
                        if not chunk:
                            break
                        output.write(chunk)
                        received += len(chunk)

                        if total:
                            percent = received * 100 // total
                            print(
                                f"\rProgress: {percent:3d}% "
                                f"({received // (1024 * 1024)} MiB)",
                                end="",
                                flush=True,
                            )
                        else:
                            print(
                                f"\rDownloaded: {received // (1024 * 1024)} MiB",
                                end="",
                                flush=True,
                            )

            if temporary.stat().st_size == 0:
                raise RuntimeError("Downloaded file is empty")

            temporary.replace(destination)
            print("\nDownload complete.")
            return True
        except Exception as exc:
            last_error = exc
            temporary.unlink(missing_ok=True)
            print(f"\nDownload attempt {attempt} failed: {exc}")
            if attempt < retries:
                time.sleep(2)

    print(f"\nDownload failed after {retries} attempts: {last_error}")
    return False


def install_proot():
    if PROOT.exists():
        try:
            PROOT.chmod(0o755)
            result = subprocess.run(
                [str(PROOT), "--version"],
                capture_output=True,
                text=True,
                timeout=15,
                env={**os.environ, "PROOT_NO_SECCOMP": "1"},
            )
            if result.returncode == 0:
                return True
        except (OSError, subprocess.SubprocessError):
            pass
        PROOT.unlink(missing_ok=True)

    if ARCH not in ("x86_64", "amd64"):
        print(f"Unsupported host architecture: {ARCH}")
        print("This script's PRoot download is for x86_64 Linux.")
        return False

    print("\nInstalling standalone PRoot binary...")
    if not download(PROOT_URL, PROOT):
        return False

    try:
        PROOT.chmod(0o755)
        result = subprocess.run(
            [str(PROOT), "--version"],
            capture_output=True,
            text=True,
            timeout=15,
            env={**os.environ, "PROOT_NO_SECCOMP": "1"},
        )
        if result.returncode != 0:
            detail = (result.stderr or result.stdout or "").strip()
            raise RuntimeError(detail or "Binary verification failed")
        print("PRoot installed and verified.")
        return True
    except (OSError, subprocess.SubprocessError, RuntimeError) as exc:
        PROOT.unlink(missing_ok=True)
        print(f"PRoot verification failed: {exc}")
        return False


def safe_extract_rootfs(archive, destination, compression):
    """Extract an untrusted rootfs without allowing writes outside destination."""
    mode = "r:xz" if compression == "xz" else "r:gz"
    destination = Path(destination).resolve()

    if not hasattr(tarfile, "data_filter"):
        raise RuntimeError(
            "Python 3.11.4+ is required for safe tar extraction. "
            "Use Python 3.12 or newer if possible."
        )

    def safe_filter(member, extraction_path):
        name = member.name

        if name.startswith("/"):
            raise tarfile.FilterError(f"Unsafe absolute archive path: {name}")

        normalized = posixpath.normpath(name)
        if normalized == ".." or normalized.startswith("../"):
            raise tarfile.FilterError(f"Path traversal in archive: {name}")

        if member.isdev() or member.isfifo():
            return None

        member = copy.copy(member)

        if member.issym() and member.linkname.startswith("/"):
            target = member.linkname.lstrip("/")
            parent = posixpath.dirname(member.name) or "."
            member.linkname = posixpath.relpath(target, parent)

        if member.islnk() and member.linkname.startswith("/"):
            member.linkname = member.linkname.lstrip("/")

        return tarfile.data_filter(member, str(destination))

    with tarfile.open(archive, mode) as tar:
        tar.extractall(path=destination, filter=safe_filter)


def valid_name(name):
    return bool(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,47}", name))


def write_resolv(destination: Path):
    """Write a usable resolv.conf inside the guest, replacing any symlink."""
    resolv = destination / "etc" / "resolv.conf"
    resolv.parent.mkdir(parents=True, exist_ok=True)
    try:
        if resolv.is_symlink():
            resolv.unlink()
        elif resolv.exists():
            # Ensure we can overwrite a read-only file
            resolv.chmod(0o644)
        resolv.write_text(DEFAULT_RESOLV, encoding="utf-8")
    except OSError as exc:
        print(f"Warning: could not write guest resolv.conf: {exc}")


def create_vps(name, os_info):
    if not valid_name(name):
        print("Invalid name. Use letters, numbers, dot, dash or underscore.")
        return

    destination = VPS_DIR / name
    archive = DOWNLOAD_DIR / f"{name}.rootfs.tar"

    if destination.exists():
        print("A VPS with this name already exists.")
        return

    box("VPS INSTALLER")
    print(f"Name: {name}")
    print(f"OS: {os_info['name']}")
    print(f"Host architecture: {ARCH}")
    print(fire_rule("═"))

    if not download(os_info["url"], archive):
        return

    try:
        destination.mkdir(parents=True, exist_ok=False)
        print("\nExtracting Linux filesystem...")
        safe_extract_rootfs(archive, destination, os_info["compression"])

        for directory in ("root", "tmp", "dev", "proc", "sys", "run", "etc"):
            (destination / directory).mkdir(parents=True, exist_ok=True)

        # Ensure /tmp permissions are usable inside the guest
        try:
            (destination / "tmp").chmod(0o1777)
        except OSError:
            pass

        write_resolv(destination)

        metadata = {
            "name": name,
            "os": os_info["name"],
            "os_id": os_info["id"],
            "architecture": ARCH,
            "created": time.strftime("%Y-%m-%d %H:%M:%S"),
            "created_by": f"INSANE HOST PRoot VPS Manager {VERSION}",
        }
        (destination / ".vps-info.json").write_text(
            json.dumps(metadata, indent=4), encoding="utf-8"
        )

        config = load_config()
        config["instances"][name] = metadata
        config["version"] = VERSION
        save_config(config)

        box("🔥 VPS INSTALLED SUCCESSFULLY 🔥")
        print(f"VPS name: {name}")
        print(f"Operating system: {os_info['name']}")
        print(f"Directory: {destination}")
        print(fire_rule("═"))
        print(paint("Powered By INSANE HOST", FIRE[8], True))
    except Exception as exc:
        print(f"\nInstallation failed: {exc}")
        shutil.rmtree(destination, ignore_errors=True)
    finally:
        archive.unlink(missing_ok=True)


def select_os():
    box("SELECT LINUX OS")
    for key, item in OS_LIST.items():
        print(f" {paint('[' + key + ']', FIRE[9], True)} {item['name']}")
    print(f" {paint('[0]', FIRE[9], True)} Back")
    print(fire_rule("═"))

    choice = ask("Select OS: ").strip()
    if choice == "0":
        return
    os_info = OS_LIST.get(choice)
    if not os_info:
        print("Invalid OS selection.")
        return

    name = ask("Enter VPS name (example: ubuntu1): ").strip()
    if not valid_name(name):
        print("Invalid VPS name. Example: ubuntu1")
        return

    create_vps(name, os_info)


def enter_vps(name):
    if not valid_name(name):
        print("Invalid VPS name.")
        return

    destination = VPS_DIR / name
    if not destination.is_dir():
        print("VPS not found.")
        return

    if not install_proot():
        return

    shell = "/bin/bash" if (destination / "bin/bash").exists() else "/bin/sh"
    if not (destination / shell.lstrip("/")).exists():
        print("No supported shell found in this root filesystem.")
        return

    # Refresh resolv.conf so DNS works inside the guest even if the
    # host moved to systemd-resolved (which keeps a symlink at /etc/resolv.conf).
    write_resolv(destination)

    command = [
        str(PROOT),
        "-0",
        "-r", str(destination),
        "-b", "/dev",
        "-b", "/proc",
        "-b", "/sys",
        "-b", "/etc/resolv.conf:/etc/resolv.conf",
        "-w", "/root",
        shell,
    ]

    env = os.environ.copy()
    env["HOME"] = "/root"
    env["USER"] = "root"
    env["LOGNAME"] = "root"
    env["SHELL"] = shell
    env["TERM"] = env.get("TERM", "xterm-256color")
    env["PROOT_NO_SECCOMP"] = "1"

    print(f"\nEntering {name}. Type 'exit' to return to the manager.\n")
    try:
        subprocess.run(command, env=env)
    except KeyboardInterrupt:
        print("\nVPS session interrupted.")
    except OSError as exc:
        print(f"Could not start VPS shell: {exc}")


def dir_size(path: Path) -> int:
    total = 0
    for root, _dirs, files in os.walk(path):
        for f in files:
            fp = os.path.join(root, f)
            try:
                total += os.path.getsize(fp)
            except OSError:
                pass
    return total


def list_vps():
    config = load_config()
    instances = config.get("instances", {})

    box("VPS INSTANCES")

    if not instances:
        print("No VPS installed.")
        return

    for name, info in instances.items():
        path = VPS_DIR / name
        state = "Installed" if path.is_dir() else "Missing files"
        print(f"Name: {name}")
        print(f"OS: {info.get('os', 'Unknown')}")
        print(f"Created: {info.get('created', 'Unknown')}")
        print(f"State: {state}")
        if path.is_dir():
            size_mb = dir_size(path) // (1024 * 1024)
            print(f"Size: {size_mb} MiB")
        print(paint("-" * 40, FIRE[5]))

    print(paint(f"Total registered VPS: {len(instances)}", FIRE[10], True))


def delete_vps():
    name = ask("Enter VPS name: ").strip()
    if not valid_name(name):
        print("Invalid VPS name.")
        return

    destination = VPS_DIR / name
    config = load_config()
    registered = name in config.get("instances", {})

    if not destination.is_dir() and not registered:
        print("VPS not found.")
        return

    confirm = ask(f"Delete VPS '{name}' and all its data? (yes/no): ")
    if confirm.strip().lower() != "yes":
        print("Deletion cancelled.")
        return

    if destination.is_dir():
        shutil.rmtree(destination, ignore_errors=True)
    config.get("instances", {}).pop(name, None)
    save_config(config)
    print(f"VPS '{name}' deleted.")


def main():
    if platform.system() != "Linux":
        print("This manager requires a Linux host.")
        return

    if sys.version_info < (3, 11, 4):
        print("Python 3.11.4 or newer is required.")
        return

    try:
        initialize()
    except OSError as exc:
        print(f"Cannot create manager directories beside root.py: {exc}")
        print("Choose a directory where your account has write permission.")
        return

    show_header(animated=True)

    while True:
        print_menu()
        choice = ask("Select: ").strip()

        if choice == "1":
            select_os()
            pause()
        elif choice == "2":
            enter_vps(ask("VPS name: ").strip())
            pause()
        elif choice == "3":
            list_vps()
            pause()
        elif choice == "4":
            delete_vps()
            pause()
        elif choice == "5":
            goodbye()
            break
        else:
            print(paint("Invalid selection.", FIRE[4], True))
            pause()

        show_header(animated=False)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nExiting...")

# Powered By INSANE HOST
