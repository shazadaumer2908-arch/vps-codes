#!/usr/bin/env python3
# INSANE HOST PROOT VPS MANAGER - Python 3 port of root.sh
# Only the standard library is used. x86_64 Linux hosts.

import os
import re
import sys
import json
import time
import shutil
import random
import signal
import tarfile
import platform
import subprocess
import urllib.request
import urllib.error
from datetime import datetime
from pathlib import Path

VERSION = "1.3.0"
WIDTH = 78

# ---------------------------------------------------------------- paths
_src = Path(sys.argv[0]).resolve() if sys.argv and sys.argv[0] and os.path.isfile(sys.argv[0]) else None
HOME_DIR = Path(os.environ.get("INSANE_HOME") or (_src.parent if _src else Path.home() / "insane-host-vps"))
BIN_DIR = HOME_DIR / "bin"
VPS_DIR = HOME_DIR / "instances"
DOWNLOAD_DIR = HOME_DIR / "downloads"
PROOT = BIN_DIR / "proot"
THEME_FILE = HOME_DIR / ".theme"

ARCH = platform.machine().lower()
PROOT_URL = "https://proot.gitlab.io/proot/bin/proot"
USER_AGENT = "INSANE-HOST-PRoot-VPS-Manager/1.3"

OS_LIST = [
    ("Ubuntu 24.04 LTS", "ubuntu-24.04",
     ["https://cloud-images.ubuntu.com/releases/server/server/24.04/release/ubuntu-24.04-server-cloudimg-amd64-root.tar.xz"]),
    ("Ubuntu 22.04 LTS", "ubuntu-22.04",
     ["https://cloud-images.ubuntu.com/releases/releases/22.04/release/ubuntu-22.04-server-cloudimg-amd64-root.tar.xz"]),
    ("Debian 11 Bullseye (EOL)", "debian-11",
     ["https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/bullseye/oci/blobs/rootfs.tar.gz",
      "https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/bullseye/slim/oci/blobs/rootfs.tar.gz",
      "https://github.com/debuerreotype/docker-debian-eol-artifacts/raw/dist-bullseye/bullseye/oci/blobs/rootfs.tar.gz",
      "https://github.com/debuerreotype/docker-debian-eol-artifacts/raw/dist-bullseye/bullseye/rootfs.tar.xz"]),
    ("Debian 12 Bookworm", "debian-12",
     ["https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/bookworm/oci/blobs/rootfs.tar.gz"]),
    ("Debian 13 Trixie", "debian-13",
     ["https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/trixie/oci/blobs/rootfs.tar.gz"]),
    ("Alpine Linux", "alpine", ["resolve:alpine"]),
]

ALPINE_BASES = [
    "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64",
    "https://mirrors.edge.kernel.org/alpine/latest-stable/releases/x86_64",
]

DEFAULT_RESOLV = "nameserver 1.1.1.1\nnameserver 8.8.8.8\nnameserver 8.8.4.4\n"

# ---------------------------------------------------------------- theme
COLOR = (sys.stdout.isatty() or bool(os.environ.get("FORCE_COLOR"))) \
    and not os.environ.get("NO_COLOR") and os.environ.get("TERM") != "dumb"

RESET = "\033[0m"
BOLD = "\033[1m"

ART_COLORS = [10, 9, 8, 7, 6]
ART = [
    r'  ___ _   _ ____    _    _   _ _____   _   _  ___  ____ _____',
    r' |_ _| \ | / ___|  / \  | \ | | ____| | | | |/ _ \/ ___|_   _|',
    r'  | ||  \| \___ \ / _ \ |  \| |  _|   | |_| | | | \___ \ | |',
    r'  | || |\  |___) / ___ \| |\  | |___  |  _  | |_| |___) || |',
    r' |___|_| \_|____/_/   \_\_| \_|_____| |_| |_|\___/|____/ |_|',
]

PALETTES = {
    "violet": [53, 54, 90, 91, 127, 128, 164, 165, 171, 207, 213, 219],
    "blue":   [17, 18, 19, 20, 21, 27, 33, 39, 45, 51, 87, 123],
    "green":  [22, 28, 34, 35, 40, 41, 46, 47, 82, 83, 118, 157],
    "fire":   [52, 88, 124, 160, 196, 202, 208, 214, 220, 226, 227, 229],
}

FIRE = []
FIRE_TOP = 0
FG = []
CELL = []
THEME = "violet"
RULE_DBL = ""
RULE_THIN = ""


def fg256(code):
    return "\033[38;5;%dm" % code


def paint(code, bold, text):
    if not COLOR:
        return text
    return (BOLD if bold else "") + FG[code] + text + RESET


def paint_raw(code, bold, text):
    if not COLOR:
        return text
    return (BOLD if bold else "") + fg256(code) + text + RESET


def build_rule(ch, w):
    if not COLOR:
        return ch * w
    n = len(FIRE)
    out = []
    for i in range(w):
        d = abs(2 * i - (w - 1))
        idx = 4 + (n - 5) * (w - 1 - d) // (w - 1)
        out.append(FG[idx] + ch)
    return BOLD + "".join(out) + RESET


def apply_theme(name):
    global FIRE, FIRE_TOP, FG, CELL, THEME, RULE_DBL, RULE_THIN
    if name not in PALETTES:
        return False
    THEME = name
    FIRE = PALETTES[name]
    FIRE_TOP = len(FIRE) - 1
    FG = [fg256(c) for c in FIRE]
    CELL = []
    for h in range(FIRE_TOP + 1):
        if h < 2:
            CELL.append(" ")
        elif h < 4:
            CELL.append(FG[h] + "░")
        elif h < 7:
            CELL.append(FG[h] + "▒")
        elif h < 9:
            CELL.append(FG[h] + "▓")
        else:
            CELL.append(FG[h] + "█")
    RULE_DBL = build_rule("═", WIDTH)
    RULE_THIN = build_rule("─", WIDTH)
    return True


def load_theme():
    name = os.environ.get("INSANE_THEME", "")
    if not name and THEME_FILE.is_file():
        try:
            name = THEME_FILE.read_text().splitlines()[0].strip()
        except Exception:
            name = ""
    if not apply_theme(name or "violet"):
        apply_theme("violet")


def center(text):
    return " " * max((WIDTH - len(text)) // 2, 0) + text


def box(title):
    print("\n%s\n%s\n%s\n" % (RULE_DBL, paint(10, 1, center(title)), RULE_DBL))


def err(msg):
    print(paint_raw(196, 1, msg))


def warn(msg):
    print(paint_raw(214, 1, msg))


# ---------------------------------------------------------------- input
def goodbye():
    print("\n" + RULE_DBL)
    print(paint(10, 1, center("Thanks for using INSANE HOST VPS MANAGER")))
    print(paint(8, 1, center("💫 POWERED BY : INSANE HOST ✨")))
    print(RULE_DBL + "\n")


def ask(prompt):
    try:
        return input(paint(9, 1, prompt)).strip()
    except EOFError:
        print()
        goodbye()
        sys.exit(0)


def pause():
    print()
    ask("Press ENTER to continue...")


def clear_screen():
    if COLOR:
        sys.stdout.write("\033[2J\033[H")
        sys.stdout.flush()


def change_theme():
    """Returns 0 = changed, 1 = invalid, 2 = back."""
    names = ["violet", "blue", "green", "fire"]
    labels = ["Neon Violet", "Ice Blue", "Toxic Green", "Classic Fire"]
    box("CHOOSE FIRE COLOR")
    for i, n in enumerate(names):
        bar = ""
        if COLOR:
            bar = "".join(fg256(c) + "█" for c in PALETTES[n]) + RESET
        cur = " " + paint(9, 1, "(current)") if n == THEME else ""
        print(" %s %-14s %s%s" % (paint(9, 1, "[%d]" % (i + 1)), labels[i], bar, cur))
    print(" %s Back\n%s" % (paint(9, 1, "[0]"), RULE_DBL))
    reply = ask("Select color: ")
    if reply == "0":
        return 2
    if reply not in ("1", "2", "3", "4"):
        err("Invalid selection.")
        return 1
    name = names[int(reply) - 1]
    apply_theme(name)
    try:
        THEME_FILE.write_text(name + "\n")
    except OSError:
        pass
    return 0


# ---------------------------------------------------------------- banner
def powered_line(frame=0):
    code = 8 if frame % 2 else 10
    return paint(code, 1, " " * 20 + "💫 POWERED BY : INSANE HOST ✨")


def fire_banner(animated):
    if not COLOR:
        for l in ART:
            print(l)
        print("\n" + " " * 20 + "💫 POWERED BY : INSANE HOST ✨")
        return
    if not animated:
        for i, l in enumerate(ART):
            print(BOLD + FG[ART_COLORS[i]] + l + RESET)
        print("\n" + powered_line(0))
        return

    W = max(len(l) for l in ART)
    H = 6
    heat = [0] * (H * W)
    for i in range((H - 1) * W, H * W):
        heat[i] = FIRE_TOP
    total = H + len(ART) + 2
    delta = [-1, 0, 0, 1]

    sys.stdout.write("\033[?25l")
    for f in range(34):
        for y in range(H - 1):
            for x in range(W):
                dec = random.randrange(4)
                nx = min(max(x - dec + 1, 0), W - 1)
                h = max(heat[(y + 1) * W + x] - dec, 0)
                heat[y * W + nx] = h
        out = []
        if f:
            out.append("\033[%dA" % total)
        for y in range(H):
            row = " " + "".join(CELL[heat[y * W + x]] for x in range(W))
            out.append(row + RESET + "\033[K\n")
        for i, l in enumerate(ART):
            idx = min(max(ART_COLORS[i] + random.choice(delta), 0), FIRE_TOP)
            out.append(BOLD + FG[idx] + l + RESET + "\033[K\n")
        out.append("\033[K\n")
        out.append(powered_line(f) + "\033[K\n")
        sys.stdout.write("".join(out))
        sys.stdout.flush()
        time.sleep(0.06)
    sys.stdout.write("\033[?25h")


def count_vps():
    if not VPS_DIR.is_dir():
        return 0
    return sum(1 for d in VPS_DIR.iterdir() if d.is_dir())


def boot_sequence():
    print("%s\n%s" % (paint(9, 1, "Boot Sequence"), RULE_THIN))
    for i in range(50):
        idx = 3 + i * 8 // 49
        sys.stdout.write(paint(idx, 0, "█"))
        sys.stdout.flush()
        if COLOR:
            time.sleep(0.015)
    print(" %s\n" % paint(10, 1, "100%"))

    supported = ARCH in ("x86_64", "amd64")
    proot_state = "ONLINE" if PROOT.exists() else "AUTO-INSTALL"
    checks = [
        ("Loading PRoot Engine", proot_state, True),
        ("Detecting Host Architecture", ARCH.upper(), supported),
        ("Initializing RootFS Manager", "READY", True),
        ("Loading Storage Manager", "READY", True),
        ("Preparing Download Engine", "READY", True),
        ("Scanning Existing VPS", "%d FOUND" % count_vps(), True),
        ("Loading Configuration", "DONE", True),
    ]
    for label, status, ok in checks:
        if ok:
            mark, status = paint(9, 1, "✔"), paint(10, 1, status)
        else:
            mark, status = paint_raw(196, 1, "✘"), paint_raw(196, 1, status)
        dots = "." * (40 - len(label))
        print("%s %s%s %s" % (mark, label, dots, status))
        if COLOR:
            time.sleep(0.05)
    print()


def host_info():
    try:
        user = os.getlogin()
    except OSError:
        import getpass
        user = getpass.getuser()
    now = datetime.now()
    print(RULE_THIN)
    rows = [
        ("Hostname", platform.node()),
        ("User", user),
        ("Kernel", platform.release()),
        ("Architecture", ARCH),
        ("Date", now.strftime("%d %b %Y")),
        ("Time", now.strftime("%I:%M:%S %p")),
    ]
    for k, v in rows:
        print("%s : %s" % (paint(8, 1, " %-12s " % k), v))
    print(RULE_THIN)


def banner(animated=False):
    fire_banner(animated)
    print("\n" + RULE_DBL)
    print(paint(11, 1, " " * 21 + "PROFESSIONAL VPS CONTROL CENTER"))
    print(paint(8, 0, " " * 18 + "Powered by PRoot • Python • RootFS • Linux") + "\n")
    if animated:
        boot_sequence()
    host_info()
    print("\n" + paint(9, 1, " " * 18 + "INSANE HOST VPS MANAGER v%s" % VERSION))
    print(paint(7, 0, " " * 15 + "Enterprise Virtualization Platform"))


def show_header(animated=False):
    clear_screen()
    banner(animated)


def print_menu():
    print()
    items = [("1", "Install New VPS"), ("2", "Enter VPS"), ("3", "List VPS"),
             ("4", "Delete VPS"), ("5", "Change Fire Color"), ("6", "Exit")]
    for k, label in items:
        print(" %s %s" % (paint(9, 1, "[%s]" % k), label))
    print(RULE_DBL)
    print(paint(8, 1, " " * 12 + "🔥 Powered By INSANE HOST 🔥") + "\n")


# ---------------------------------------------------------------- helpers
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,47}$")


def valid_name(name):
    return bool(NAME_RE.match(name))


def info_get(path, key):
    try:
        for line in Path(path).read_text().splitlines():
            if line.startswith(key + "="):
                return line[len(key) + 1:]
    except OSError:
        pass
    return ""


def http_open(url, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    return urllib.request.urlopen(req, timeout=timeout)


def progress(done, total):
    if total > 0:
        pct = done * 100 // total
        bar = "#" * (pct * 40 // 100)
        sys.stdout.write("\r[%-40s] %3d%% %6.1f MiB" % (bar, pct, done / 1048576))
    else:
        sys.stdout.write("\r%6.1f MiB" % (done / 1048576))
    sys.stdout.flush()


def download(url, dest, retries=3):
    dest = Path(dest)
    part = Path(str(dest) + ".part")
    for attempt in range(1, retries + 1):
        print("\nDownloading (attempt %d/%d):\n%s" % (attempt, retries, url))
        try:
            with http_open(url) as r, open(part, "wb") as f:
                total = int(r.headers.get("Content-Length") or 0)
                done = 0
                while True:
                    chunk = r.read(262144)
                    if not chunk:
                        break
                    f.write(chunk)
                    done += len(chunk)
                    progress(done, total)
            print()
            if part.exists() and part.stat().st_size > 0:
                os.replace(part, dest)
                print("Download complete.")
                return True
            print("Download attempt %d failed: Downloaded file is empty" % attempt)
        except urllib.error.HTTPError as e:
            part.unlink(missing_ok=True)
            if e.code in (404, 403, 410):
                print("\nFile not found at this address.")
                return False
            print("\nDownload attempt %d failed (HTTP %d)" % (attempt, e.code))
        except KeyboardInterrupt:
            part.unlink(missing_ok=True)
            raise
        except Exception as e:
            print("\nDownload attempt %d failed (%s)" % (attempt, e))
        part.unlink(missing_ok=True)
        if attempt < retries:
            time.sleep(2)
    print("\nDownload failed after %d attempts." % retries)
    return False


def version_key(s):
    return tuple(int(x) for x in re.findall(r"\d+", s))


def resolve_alpine_url():
    pattern = re.compile(r"alpine-minirootfs-\d+\.\d+\.\d+-x86_64\.tar\.gz")
    for base in ALPINE_BASES:
        for suffix in ("/latest-releases.yaml", "/"):
            try:
                with http_open(base + suffix, 20) as r:
                    text = r.read().decode("utf-8", "replace")
            except Exception:
                continue
            files = sorted(set(pattern.findall(text)), key=version_key)
            if files:
                return base + "/" + files[-1]
    return None


def proot_ok():
    if not (PROOT.exists() and os.access(PROOT, os.X_OK)):
        return False
    try:
        env = dict(os.environ, PROOT_NO_SECCOMP="1")
        r = subprocess.run([str(PROOT), "--version"], env=env, timeout=15,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return r.returncode == 0
    except Exception:
        return False


def install_proot():
    if PROOT.exists():
        os.chmod(PROOT, 0o755)
        if proot_ok():
            return True
        PROOT.unlink(missing_ok=True)

    if ARCH not in ("x86_64", "amd64"):
        print("Unsupported host architecture: %s" % ARCH)
        print("This script's PRoot download is for x86_64 Linux.")
        return False

    print("\nInstalling standalone PRoot binary...")
    if not download(PROOT_URL, PROOT):
        return False
    os.chmod(PROOT, 0o755)
    if proot_ok():
        print("PRoot installed and verified.")
        return True
    try:
        env = dict(os.environ, PROOT_NO_SECCOMP="1")
        r = subprocess.run([str(PROOT), "--version"], env=env, capture_output=True, text=True, timeout=15)
        detail = (r.stdout + r.stderr).strip()
    except Exception as e:
        detail = str(e)
    PROOT.unlink(missing_ok=True)
    print("PRoot verification failed: %s" % (detail or "Binary verification failed"))
    return False


def extract_rootfs(archive, dest):
    dest = Path(dest)
    real_dest = os.path.realpath(dest)
    try:
        with tarfile.open(archive, "r:*") as tar:
            tar.errorlevel = 0
            for m in tar:
                name = m.name.lstrip("./").lstrip("/")
                if not name or name == "dev" or name.startswith("dev/"):
                    continue
                if ".." in Path(name).parts:
                    continue
                if m.isdev() or m.isfifo():
                    continue
                target = os.path.realpath(os.path.join(dest, name))
                if target != real_dest and not target.startswith(real_dest + os.sep):
                    continue
                m.name = name
                m.uid = m.gid = os.getuid()
                m.uname = m.gname = ""
                if m.isdir():
                    m.mode |= 0o700
                elif m.isfile():
                    m.mode |= 0o600
                try:
                    tar.extract(m, dest, set_attrs=True, numeric_owner=False)
                except (OSError, tarfile.TarError):
                    pass
    except (tarfile.TarError, OSError, EOFError) as e:
        err("Extraction failed (%s)" % e)
        return False
    return True


def write_resolv(dest):
    dest = Path(dest)
    etc = dest / "etc"
    real_dest = os.path.realpath(dest)
    if etc.is_symlink():
        real_etc = os.path.realpath(etc)
        if not real_etc.startswith(real_dest + os.sep):
            etc.unlink()
    etc.mkdir(parents=True, exist_ok=True)
    resolv = etc / "resolv.conf"
    if resolv.is_symlink():
        resolv.unlink()
    elif resolv.exists():
        try:
            os.chmod(resolv, 0o644)
        except OSError:
            pass
    try:
        resolv.write_text(DEFAULT_RESOLV)
    except OSError:
        print("Warning: could not write guest resolv.conf")


def fix_eol_sources(dest):
    dest = Path(dest)
    cands = [dest / "etc/apt/sources.list"]
    sld = dest / "etc/apt/sources.list.d"
    if sld.is_dir():
        cands += list(sld.iterdir())
    files = []
    for f in cands:
        try:
            if f.is_file() and not f.is_symlink() and "deb.debian.org" in f.read_text():
                files.append(f)
        except OSError:
            pass
    if not files:
        return
    try:
        with http_open("http://deb.debian.org/debian/dists/bullseye/Release", 8):
            return
    except Exception:
        pass
    for f in files:
        t = f.read_text()
        t = t.replace("://deb.debian.org/debian-security", "://archive.debian.org/debian-security")
        t = t.replace("://deb.debian.org/debian", "://archive.debian.org/debian")
        f.write_text(t)
    conf = dest / "etc/apt/apt.conf.d"
    conf.mkdir(parents=True, exist_ok=True)
    (conf / "99insane-archive").write_text('Acquire::Check-Valid-Until "false";\n')
    print("Debian 11 is end-of-life: apt now uses archive.debian.org")


def harden_guest(dest):
    dest = Path(dest)
    apt = dest / "etc/apt"
    conf = apt / "apt.conf.d"
    if not apt.is_dir() or apt.is_symlink() or conf.is_symlink():
        return
    try:
        conf.mkdir(parents=True, exist_ok=True)
        (conf / "99insane-proot").write_text(
            "// Added by INSANE HOST: apt sandbox user is not usable inside PRoot\n"
            'APT::Sandbox::User "root";\n')
    except OSError:
        return
    if info_get(dest / ".vps-info", "os_id") == "debian-11":
        fix_eol_sources(dest)


def rmtree(path):
    def onerr(func, p, exc):
        try:
            os.chmod(p, 0o700)
            os.chmod(os.path.dirname(p), 0o700)
            func(p)
        except OSError:
            pass
    for root, dirs, files in os.walk(path):
        try:
            os.chmod(root, os.stat(root).st_mode | 0o700)
        except OSError:
            pass
    shutil.rmtree(path, onerror=onerr)


def dir_size_mib(path):
    total = 0
    for root, dirs, files in os.walk(path):
        for f in files:
            try:
                total += os.lstat(os.path.join(root, f)).st_size
            except OSError:
                pass
    return total // 1048576


# ---------------------------------------------------------------- actions
def create_vps(name, os_name, os_id, os_urls):
    if not valid_name(name):
        print("Invalid name. Use letters, numbers, dot, dash or underscore.")
        return
    dest = VPS_DIR / name
    archive = DOWNLOAD_DIR / (name + ".rootfs.tar")
    if dest.exists():
        print("A VPS with this name already exists.")
        return

    box("VPS INSTALLER")
    print("Name: %s\nOS: %s\nHost architecture: %s\n%s" % (name, os_name, ARCH, RULE_DBL))

    urls = list(os_urls)
    if urls == ["resolve:alpine"]:
        print("\nFinding the latest Alpine release...")
        u = resolve_alpine_url()
        if not u:
            err("Could not find the latest Alpine rootfs. Check your internet connection.")
            return
        print("Latest: %s" % u.rsplit("/", 1)[-1])
        urls = [u]

    used = None
    for n, url in enumerate(urls, 1):
        if len(urls) > 1:
            print("\nSource %d of %d" % (n, len(urls)))
        if download(url, archive):
            used = url
            break
    if not used:
        err("Download failed: no working source for %s." % os_name)
        archive.unlink(missing_ok=True)
        return

    dest.mkdir(parents=True, exist_ok=True)
    print("\nExtracting Linux filesystem (this can take a while)...")
    if not extract_rootfs(archive, dest):
        print("\nInstallation failed.")
        rmtree(dest)
        archive.unlink(missing_ok=True)
        return

    for d in ("root", "tmp", "dev", "proc", "sys", "run", "etc"):
        (dest / d).mkdir(exist_ok=True)
    try:
        os.chmod(dest / "tmp", 0o1777)
    except OSError:
        pass

    write_resolv(dest)
    (dest / ".vps-info").write_text(
        "name=%s\nos=%s\nos_id=%s\narchitecture=%s\ncreated=%s\ncreated_by=INSANE HOST PRoot VPS Manager %s\n"
        % (name, os_name, os_id, ARCH, datetime.now().strftime("%Y-%m-%d %H:%M:%S"), VERSION))

    harden_guest(dest)
    archive.unlink(missing_ok=True)

    box("🔥 VPS INSTALLED SUCCESSFULLY 🔥")
    print("VPS name: %s\nOperating system: %s\nDirectory: %s\n%s" % (name, os_name, dest, RULE_DBL))
    print(paint(8, 1, "Powered By INSANE HOST"))


def select_os():
    box("SELECT LINUX OS")
    for i, (n, _, _) in enumerate(OS_LIST):
        print(" %s %s" % (paint(9, 1, "[%d]" % (i + 1)), n))
    print(" %s Back\n%s" % (paint(9, 1, "[0]"), RULE_DBL))

    choice = ask("Select OS: ")
    if choice == "0":
        return
    if not choice.isdigit() or not (1 <= int(choice) <= len(OS_LIST)):
        print("Invalid OS selection.")
        return
    os_name, os_id, urls = OS_LIST[int(choice) - 1]
    name = ask("Enter VPS name (example: ubuntu1): ")
    if not valid_name(name):
        print("Invalid VPS name. Example: ubuntu1")
        return
    create_vps(name, os_name, os_id, urls)


def enter_vps(name):
    if not valid_name(name):
        print("Invalid VPS name.")
        return
    dest = VPS_DIR / name
    if not dest.is_dir():
        print("VPS not found.")
        return
    if not install_proot():
        return

    shell = "/bin/sh"
    if (dest / "bin/bash").exists():
        shell = "/bin/bash"
    sp = str(dest) + shell
    if not os.path.exists(sp) and not os.path.islink(sp):
        print("No supported shell found in this root filesystem.")
        return

    write_resolv(dest)
    harden_guest(dest)
    print("\nEntering %s. Type 'exit' to return to the manager.\n" % name)

    env = dict(os.environ)
    env.update({
        "HOME": "/root", "USER": "root", "LOGNAME": "root", "SHELL": shell,
        "TERM": os.environ.get("TERM", "xterm-256color"),
        "PROOT_NO_SECCOMP": "1", "LANG": "C.UTF-8",
        "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
    })
    cmd = [str(PROOT), "-0", "-r", str(dest),
           "-b", "/dev", "-b", "/proc", "-b", "/sys",
           "-b", "/etc/resolv.conf:/etc/resolv.conf",
           "-w", "/root", shell]

    old = signal.signal(signal.SIGINT, signal.SIG_IGN)
    try:
        subprocess.call(cmd, env=env, preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
    except Exception as e:
        err("Could not start PRoot: %s" % e)
    finally:
        signal.signal(signal.SIGINT, old)


def list_vps():
    box("VPS INSTANCES")
    count = 0
    dirs = sorted(d for d in VPS_DIR.iterdir() if d.is_dir()) if VPS_DIR.is_dir() else []
    for d in dirs:
        info = d / ".vps-info"
        print("Name: %s" % d.name)
        print("OS: %s" % (info_get(info, "os") or "Unknown"))
        print("Created: %s" % (info_get(info, "created") or "Unknown"))
        print("State: Installed")
        print("Size: %d MiB" % dir_size_mib(d))
        print(paint(5, 0, "-" * 40))
        count += 1
    if count == 0:
        print("No VPS installed.")
        return
    print(paint(10, 1, "Total registered VPS: %d" % count))


def delete_vps():
    name = ask("Enter VPS name: ")
    if not valid_name(name):
        print("Invalid VPS name.")
        return
    dest = VPS_DIR / name
    if not dest.is_dir():
        print("VPS not found.")
        return
    if ask("Delete VPS '%s' and all its data? (yes/no): " % name).lower() != "yes":
        print("Deletion cancelled.")
        return
    rmtree(dest)
    print("VPS '%s' deleted." % name)


# ---------------------------------------------------------------- main
def main():
    if platform.system() != "Linux":
        print("This manager requires a Linux host.")
        return 1
    try:
        for d in (BIN_DIR, VPS_DIR, DOWNLOAD_DIR):
            d.mkdir(parents=True, exist_ok=True)
    except OSError:
        print("Cannot create manager directories in: %s" % HOME_DIR)
        print("Choose a directory where your account has write permission (set INSANE_HOME).")
        return 1

    load_theme()
    show_header(True)

    try:
        while True:
            print_menu()
            reply = ask("Select: ")
            if reply == "1":
                select_os(); pause()
            elif reply == "2":
                enter_vps(ask("VPS name: ")); pause()
            elif reply == "3":
                list_vps(); pause()
            elif reply == "4":
                delete_vps(); pause()
            elif reply == "5":
                rc = change_theme()
                if rc == 0:
                    show_header(True)
                    continue
                if rc == 1:
                    pause()
            elif reply == "6":
                goodbye()
                break
            else:
                err("Invalid selection.")
                pause()
            show_header(False)
    except KeyboardInterrupt:
        print("\nExiting...")
        return 130
    finally:
        sys.stdout.write("\033[?25h\033[0m")
        sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
