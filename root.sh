#!/bin/bash
# ╔══════════════════════════════════════════════════════════════╗
# ║                 INSANE HOST PROOT VPS MANAGER                ║
# ║                   Pure Bash + curl edition                   ║
# ╚══════════════════════════════════════════════════════════════╝
#
# - No apt/sudo required
# - No Python, no third-party packages (only bash, curl, tar, xz/gzip)
# - Stores all files beside this script
#   (or in ~/insane-host-vps when run via: bash <(curl -fsSL URL))
# - Supports x86_64 Linux hosts
#
# Powered by INSANE HOST

set -uo pipefail

VERSION="1.3.0"

# Make sure box-drawing characters / emoji render and measure correctly
if [[ "$(locale charmap 2>/dev/null)" != "UTF-8" ]]; then
    export LC_ALL=C.UTF-8
fi

# ----------------------------------------------------------------------
#  Paths
# ----------------------------------------------------------------------
_src="${BASH_SOURCE[0]:-}"
if [[ -n "$_src" && -f "$_src" && "$_src" != /dev/* && "$_src" != /proc/* ]]; then
    HOME_DIR="$(cd "$(dirname "$_src")" && pwd)"
else
    HOME_DIR="${HOME:-$PWD}/insane-host-vps"
fi
HOME_DIR="${INSANE_HOME:-$HOME_DIR}"

BIN_DIR="$HOME_DIR/bin"
VPS_DIR="$HOME_DIR/instances"
DOWNLOAD_DIR="$HOME_DIR/downloads"
PROOT="$BIN_DIR/proot"
THEME_FILE="$HOME_DIR/.theme"

ARCH="$(uname -m | tr '[:upper:]' '[:lower:]')"
PROOT_URL="https://proot.gitlab.io/proot/bin/proot"
USER_AGENT="INSANE-HOST-PRoot-VPS-Manager/1.3"

# Ubuntu root tarballs are official cloud-image root filesystems.
# Debian rootfs archives are published by debuerreotype (OCI layer, .tar.gz).
# Alpine publishes a minimal root filesystem tarball.
OS_NAMES=("Ubuntu 24.04 LTS" "Ubuntu 22.04 LTS" "Debian 11 Bullseye (EOL)" "Debian 12 Bookworm" "Debian 13 Trixie" "Alpine Linux")
OS_IDS=("ubuntu-24.04" "ubuntu-22.04" "debian-11" "debian-12" "debian-13" "alpine")
# Each entry may hold several space-separated sources; they are tried in order.
OS_URLS=(
    "https://cloud-images.ubuntu.com/releases/server/server/24.04/release/ubuntu-24.04-server-cloudimg-amd64-root.tar.xz"
    "https://cloud-images.ubuntu.com/releases/releases/22.04/release/ubuntu-22.04-server-cloudimg-amd64-root.tar.xz"
    "resolve:debian-11"
    "https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/bookworm/oci/blobs/rootfs.tar.gz"
    "https://github.com/debuerreotype/docker-debian-artifacts/raw/dist-amd64/trixie/oci/blobs/rootfs.tar.gz"
    "resolve:alpine"
)

# Alpine only publishes versioned file names (e.g. alpine-minirootfs-3.25.0-x86_64.tar.gz),
# so the current name is looked up at install time.
ALPINE_BASES=(
    "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64"
    "https://mirrors.edge.kernel.org/alpine/latest-stable/releases/x86_64"
)

DEFAULT_RESOLV=$'nameserver 1.1.1.1\nnameserver 8.8.8.8\nnameserver 8.8.4.4\n'

# ----------------------------------------------------------------------
#  INSANE HOST branding + fire theme
# ----------------------------------------------------------------------
if [[ -t 1 || -n "${FORCE_COLOR:-}" ]] && [[ -z "${NO_COLOR:-}" ]] && [[ "${TERM:-}" != "dumb" ]]; then
    COLOR=1
else
    COLOR=0
fi

RESET=$'\033[0m'
BOLD=$'\033[1m'
WIDTH=78

# gold at the top -> deep orange at the bottom (indexes into the palette)
ART_COLORS=(10 9 8 7 6)
ART=(
    '  ___ _   _ ____    _    _   _ _____   _   _  ___  ____ _____'
    ' |_ _| \ | / ___|  / \  | \ | | ____| | | | |/ _ \/ ___|_   _|'
    '  | ||  \| \___ \ / _ \ |  \| |  _|   | |_| | | | \___ \ | |'
    '  | || |\  |___) / ___ \| |\  | |___  |  _  | |_| |___) || |'
    ' |___|_| \_|____/_/   \_\_| \_|_____| |_| |_|\___/|____/ |_|'
)

FIRE=()
FIRE_TOP=0
FG=()
CELL=()
THEME="violet"

# Fire palettes: 12 colors, darkest embers -> hottest core
palette_for() {
    case "$1" in
        violet) echo "53 54 90 91 127 128 164 165 171 207 213 219" ;;
        blue)   echo "17 18 19 20 21 27 33 39 45 51 87 123" ;;
        green)  echo "22 28 34 35 40 41 46 47 82 83 118 157" ;;
        fire)   echo "52 88 124 160 196 202 208 214 220 226 227 229" ;;
        *)      return 1 ;;
    esac
}

# paint CODE BOLD TEXT...  -> colored text (plain when colors are off)
paint() {
    local code=$1 bold=$2 b=""
    shift 2
    if (( COLOR )); then
        [[ "$bold" == 1 ]] && b="$BOLD"
        printf '%s%s%s%s' "$b" "${FG[code]}" "$*" "$RESET"
    else
        printf '%s' "$*"
    fi
}

# A line that glows: hot in the middle, ember-red at the edges
build_rule() {
    local ch=$1 w=$2 i d idx out="" n=${#FIRE[@]}
    if (( ! COLOR )); then
        for ((i = 0; i < w; i++)); do out+="$ch"; done
        printf '%s' "$out"
        return
    fi
    for ((i = 0; i < w; i++)); do
        d=$(( 2 * i - (w - 1) ))
        (( d < 0 )) && d=$(( -d ))
        idx=$(( 4 + (n - 5) * (w - 1 - d) / (w - 1) ))
        out+="${FG[idx]}${ch}"
    done
    printf '%s%s%s' "$BOLD" "$out" "$RESET"
}
RULE_DBL=""
RULE_THIN=""

# Build every color-dependent table for the chosen theme
apply_theme() {
    local name=$1 pal i h
    pal="$(palette_for "$name")" || return 1
    THEME="$name"
    FIRE=($pal)
    FIRE_TOP=$(( ${#FIRE[@]} - 1 ))

    FG=()
    for i in "${!FIRE[@]}"; do
        FG[i]=$'\033[38;5;'"${FIRE[i]}"'m'
    done

    # One cell of flame per heat level
    CELL=()
    for ((h = 0; h <= FIRE_TOP; h++)); do
        if (( h < 2 )); then
            CELL[h]=" "
        elif (( h < 4 )); then
            CELL[h]="${FG[h]}░"
        elif (( h < 7 )); then
            CELL[h]="${FG[h]}▒"
        elif (( h < 9 )); then
            CELL[h]="${FG[h]}▓"
        else
            CELL[h]="${FG[h]}█"
        fi
    done

    RULE_DBL="$(build_rule "═" "$WIDTH")"
    RULE_THIN="$(build_rule "─" "$WIDTH")"
}

# Theme: INSANE_THEME env var > saved choice > default (neon violet)
THEME_NAME="${INSANE_THEME:-}"
if [[ -z "$THEME_NAME" && -r "$THEME_FILE" ]]; then
    THEME_NAME="$(head -n 1 "$THEME_FILE" 2>/dev/null)"
fi
apply_theme "${THEME_NAME:-violet}" || apply_theme violet

center() {
    local pad=$(( (WIDTH - ${#1}) / 2 ))
    (( pad < 0 )) && pad=0
    printf '%*s%s' "$pad" "" "$1"
}

box() {
    printf '\n%s\n%s\n%s\n\n' "$RULE_DBL" "$(paint 10 1 "$(center "$1")")" "$RULE_DBL"
}

# paint_raw 256COLOR BOLD TEXT...  (theme independent)
paint_raw() {
    local code=$1 bold=$2 b=""
    shift 2
    if (( COLOR )); then
        [[ "$bold" == 1 ]] && b="$BOLD"
        printf '%s\033[38;5;%sm%s%s' "$b" "$code" "$*" "$RESET"
    else
        printf '%s' "$*"
    fi
}

err()  { printf '%s\n' "$(paint_raw 196 1 "$*")"; }
warn() { printf '%s\n' "$(paint_raw 214 1 "$*")"; }

# ----------------------------------------------------------------------
#  Input (works with: bash root.sh, bash <(curl ...) and curl ... | bash)
# ----------------------------------------------------------------------
INFD=0
if [[ ! -t 0 ]] && { exec 3</dev/tty; } 2>/dev/null; then
    INFD=3
fi

goodbye() {
    printf '\n%s\n' "$RULE_DBL"
    paint 10 1 "$(center "Thanks for using INSANE HOST VPS MANAGER")"; printf '\n'
    paint 8 1 "$(center "💫 POWERED BY : INSANE HOST ✨")"; printf '\n'
    printf '%s\n\n' "$RULE_DBL"
}

ask() {
    printf '%s' "$(paint 9 1 "$1")"
    if ! IFS= read -r -u "$INFD" REPLY; then
        printf '\n'
        goodbye
        exit 0
    fi
    # trim surrounding whitespace
    REPLY="${REPLY#"${REPLY%%[![:space:]]*}"}"
    REPLY="${REPLY%"${REPLY##*[![:space:]]}"}"
}

pause() {
    printf '\n'
    ask "Press ENTER to continue..."
}

clear_screen() {
    (( COLOR )) && printf '\033[2J\033[H'
}

# Returns 0 = theme changed, 1 = invalid choice, 2 = back
change_theme() {
    local -a names=(violet blue green fire)
    local -a labels=("Neon Violet" "Ice Blue" "Toxic Green" "Classic Fire")
    local i code bar

    box "CHOOSE FIRE COLOR"
    for i in "${!names[@]}"; do
        bar=""
        if (( COLOR )); then
            for code in $(palette_for "${names[i]}"); do
                bar+=$'\033[38;5;'"${code}m█"
            done
            bar+="$RESET"
        fi
        printf ' %s %-14s %s' "$(paint 9 1 "[$(( i + 1 ))]")" "${labels[i]}" "$bar"
        [[ "${names[i]}" == "$THEME" ]] && printf ' %s' "$(paint 9 1 "(current)")"
        printf '\n'
    done
    printf ' %s Back\n%s\n' "$(paint 9 1 "[0]")" "$RULE_DBL"

    ask "Select color: "
    [[ "$REPLY" == "0" ]] && return 2
    if ! [[ "$REPLY" =~ ^[1-4]$ ]]; then
        err "Invalid selection."
        return 1
    fi
    apply_theme "${names[REPLY - 1]}"
    printf '%s\n' "${names[REPLY - 1]}" > "$THEME_FILE" 2>/dev/null
    return 0
}

# ----------------------------------------------------------------------
#  Fire animation + header
# ----------------------------------------------------------------------
powered_line() {
    local frame=${1:-0} code=10
    (( frame % 2 )) && code=8
    paint "$code" 1 "                    💫 POWERED BY : INSANE HOST ✨"
}

fire_banner() {
    local animated=$1 i l idx

    if (( ! COLOR )); then
        for l in "${ART[@]}"; do printf '%s\n' "$l"; done
        printf '\n%s\n' "                    💫 POWERED BY : INSANE HOST ✨"
        return
    fi

    if [[ "$animated" != 1 ]]; then
        for i in "${!ART[@]}"; do
            printf '%s%s%s%s\n' "$BOLD" "${FG[${ART_COLORS[i]}]}" "${ART[i]}" "$RESET"
        done
        printf '\n%s\n' "$(powered_line 0)"
        return
    fi

    local W=0 H=6 f y x h dec nx total out row
    local -a heat=() delta=(-1 0 0 1)
    for l in "${ART[@]}"; do (( ${#l} > W )) && W=${#l}; done
    for ((i = 0; i < H * W; i++)); do heat[i]=0; done
    for ((i = (H - 1) * W; i < H * W; i++)); do heat[i]=$FIRE_TOP; done
    total=$(( H + ${#ART[@]} + 2 ))

    printf '\033[?25l'
    for ((f = 0; f < 34; f++)); do
        # advance the flame simulation
        for ((y = 0; y < H - 1; y++)); do
            for ((x = 0; x < W; x++)); do
                dec=$(( RANDOM % 4 ))
                nx=$(( x - dec + 1 ))
                (( nx < 0 )) && nx=0
                (( nx > W - 1 )) && nx=$(( W - 1 ))
                h=$(( heat[(y + 1) * W + x] - dec ))
                (( h < 0 )) && h=0
                heat[y * W + nx]=$h
            done
        done

        out=""
        (( f )) && out=$'\033['"$total"'A'
        for ((y = 0; y < H; y++)); do
            row=" "
            for ((x = 0; x < W; x++)); do
                row+="${CELL[heat[y * W + x]]}"
            done
            out+="${row}${RESET}"$'\033[K\n'
        done
        for i in "${!ART[@]}"; do
            idx=$(( ART_COLORS[i] + delta[RANDOM % 4] ))
            (( idx < 0 )) && idx=0
            (( idx > FIRE_TOP )) && idx=$FIRE_TOP
            out+="${BOLD}${FG[idx]}${ART[i]}${RESET}"$'\033[K\n'
        done
        out+=$'\033[K\n'
        out+="$(powered_line "$f")"$'\033[K\n'

        printf '%s' "$out"
        sleep 0.06
    done
    printf '\033[?25h'
}

count_vps() {
    local n=0 d
    for d in "$VPS_DIR"/*/; do
        [[ -d "$d" ]] && n=$(( n + 1 ))
    done
    printf '%s' "$n"
}

boot_sequence() {
    local i idx label status ok mark dots count supported

    printf '%s\n%s\n' "$(paint 9 1 "Boot Sequence")" "$RULE_THIN"

    for ((i = 0; i < 50; i++)); do
        idx=$(( 3 + i * 8 / 49 ))
        printf '%s' "$(paint "$idx" 0 "█")"
        (( COLOR )) && sleep 0.015
    done
    printf ' %s\n\n' "$(paint 10 1 "100%")"

    count="$(count_vps)"
    supported=1
    [[ "$ARCH" == "x86_64" || "$ARCH" == "amd64" ]] || supported=0

    local proot_state="AUTO-INSTALL"
    [[ -e "$PROOT" ]] && proot_state="ONLINE"

    local -a checks=(
        "Loading PRoot Engine|$proot_state|1"
        "Detecting Host Architecture|${ARCH^^}|$supported"
        "Initializing RootFS Manager|READY|1"
        "Loading Storage Manager|READY|1"
        "Preparing Download Engine|READY|1"
        "Scanning Existing VPS|$count FOUND|1"
        "Loading Configuration|DONE|1"
    )
    local entry
    for entry in "${checks[@]}"; do
        IFS='|' read -r label status ok <<< "$entry"
        if [[ "$ok" == 1 ]]; then
            mark="$(paint 9 1 "✔")"
            status="$(paint 10 1 "$status")"
        else
            mark="$(paint_raw 196 1 "✘")"
            status="$(paint_raw 196 1 "$status")"
        fi
        dots="$(printf '%*s' $(( 40 - ${#label} )) '' | tr ' ' '.')"
        printf '%s %s%s %s\n' "$mark" "$label" "$dots" "$status"
        (( COLOR )) && sleep 0.05
    done
    printf '\n'
}

host_info() {
    local host user
    host="$(hostname 2>/dev/null || uname -n)"
    user="$(id -un 2>/dev/null || echo unknown)"

    printf '%s\n' "$RULE_THIN"
    printf '%s : %s\n' "$(paint 8 1 " Hostname     ")" "$host"
    printf '%s : %s\n' "$(paint 8 1 " User         ")" "$user"
    printf '%s : %s\n' "$(paint 8 1 " Kernel       ")" "$(uname -r)"
    printf '%s : %s\n' "$(paint 8 1 " Architecture ")" "$ARCH"
    printf '%s : %s\n' "$(paint 8 1 " Date         ")" "$(date '+%d %b %Y')"
    printf '%s : %s\n' "$(paint 8 1 " Time         ")" "$(date '+%I:%M:%S %p')"
    printf '%s\n' "$RULE_THIN"
}

banner() {
    local animated=${1:-0}
    fire_banner "$animated"
    printf '\n%s\n' "$RULE_DBL"
    printf '%s\n' "$(paint 11 1 "                     PROFESSIONAL VPS CONTROL CENTER")"
    printf '%s\n\n' "$(paint 8 0 "                  Powered by PRoot • Bash • RootFS • Linux")"
    (( animated )) && boot_sequence
    host_info
    printf '\n%s\n' "$(paint 9 1 "                  INSANE HOST VPS MANAGER v${VERSION}")"
    printf '%s\n' "$(paint 7 0 "               Enterprise Virtualization Platform")"
}

show_header() {
    clear_screen
    banner "${1:-0}"
}

print_menu() {
    printf '\n'
    local -a items=("1|Install New VPS" "2|Enter VPS" "3|List VPS" "4|Delete VPS" "5|Change Fire Color" "6|Exit")
    local entry key label
    for entry in "${items[@]}"; do
        IFS='|' read -r key label <<< "$entry"
        printf ' %s %s\n' "$(paint 9 1 "[$key]")" "$label"
    done
    printf '%s\n' "$RULE_DBL"
    printf '%s\n\n' "$(paint 8 1 "            🔥 Powered By INSANE HOST 🔥")"
}

# ----------------------------------------------------------------------
#  Core helpers
# ----------------------------------------------------------------------
initialize() {
    mkdir -p "$BIN_DIR" "$VPS_DIR" "$DOWNLOAD_DIR"
}

valid_name() {
    [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,47}$ ]]
}

info_get() {
    # info_get FILE KEY
    sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1
}

download() {
    local url=$1 destination=$2 retries=${3:-3} attempt rc
    local part="${destination}.part"

    for ((attempt = 1; attempt <= retries; attempt++)); do
        printf '\nDownloading (attempt %d/%d):\n%s\n' "$attempt" "$retries" "$url"
        curl -fL --connect-timeout 30 --speed-limit 1 --speed-time 60 \
            -A "$USER_AGENT" --progress-bar -o "$part" "$url"
        rc=$?

        if (( rc == 0 )); then
            if [[ -s "$part" ]]; then
                mv -f "$part" "$destination"
                printf 'Download complete.\n'
                return 0
            fi
            printf 'Download attempt %d failed: Downloaded file is empty\n' "$attempt"
        elif (( rc == 22 || rc == 37 )); then
            # 404 and friends: retrying the same address will not help
            rm -f "$part"
            printf 'File not found at this address.\n'
            return 1
        else
            printf '\nDownload attempt %d failed (curl exit code %d)\n' "$attempt" "$rc"
        fi
        rm -f "$part"
        (( attempt < retries )) && sleep 2
    done

    printf '\nDownload failed after %d attempts.\n' "$retries"
    return 1
}

# Find the newest official Debian 11 cloud rootfs tarball.
# Debian publishes an extractable generic-amd64 .tar.xz in dated directories.
resolve_debian11_url() {
    local base listing stamp file
    local -a bases=(
        "https://cloudfront.debian.net/cdimage/cloud/bullseye"
        "https://cdimage.debian.org/cdimage/cloud/bullseye"
    )
    for base in "${bases[@]}"; do
        listing="$(curl -fsSL --connect-timeout 20 --retry 2 -A "$USER_AGENT" "$base/" 2>/dev/null || true)"
        stamp="$(printf '%s\n' "$listing" | grep -Eo '[0-9]{8}-[0-9]{4}/' | tr -d '/' | sort -V | tail -n 1)"
        [[ -n "$stamp" ]] || continue
        file="debian-11-generic-amd64-${stamp}.tar.xz"
        if curl -fsI --connect-timeout 15 -A "$USER_AGENT" "$base/$stamp/$file" >/dev/null 2>&1; then
            printf '%s/%s/%s' "$base" "$stamp" "$file"
            return 0
        fi
    done
    return 1
}

# Find the newest Alpine minirootfs file name (there is no "latest" file name)
resolve_alpine_url() {
    local base file pattern='alpine-minirootfs-[0-9]+\.[0-9]+\.[0-9]+-x86_64\.tar\.gz'

    for base in "${ALPINE_BASES[@]}"; do
        # 1) latest-releases.yaml lists the current release files
        file="$(curl -fsSL --connect-timeout 20 --retry 2 -A "$USER_AGENT" \
            "$base/latest-releases.yaml" 2>/dev/null | grep -Eo "$pattern" | sort -uV | tail -n 1)"
        # 2) fall back to the directory listing
        if [[ -z "$file" ]]; then
            file="$(curl -fsSL --connect-timeout 20 --retry 2 -A "$USER_AGENT" \
                "$base/" 2>/dev/null | grep -Eo "$pattern" | sort -uV | tail -n 1)"
        fi
        if [[ -n "$file" ]]; then
            printf '%s/%s' "$base" "$file"
            return 0
        fi
    done
    return 1
}

proot_ok() {
    [[ -x "$PROOT" ]] || return 1
    if command -v timeout >/dev/null 2>&1; then
        PROOT_NO_SECCOMP=1 timeout 15 "$PROOT" --version >/dev/null 2>&1
    else
        PROOT_NO_SECCOMP=1 "$PROOT" --version >/dev/null 2>&1
    fi
}

install_proot() {
    if [[ -e "$PROOT" ]]; then
        chmod 755 "$PROOT" 2>/dev/null
        proot_ok && return 0
        rm -f "$PROOT"
    fi

    if [[ "$ARCH" != "x86_64" && "$ARCH" != "amd64" ]]; then
        printf 'Unsupported host architecture: %s\n' "$ARCH"
        printf "This script's PRoot download is for x86_64 Linux.\n"
        return 1
    fi

    printf '\nInstalling standalone PRoot binary...\n'
    download "$PROOT_URL" "$PROOT" || return 1

    chmod 755 "$PROOT"
    if proot_ok; then
        printf 'PRoot installed and verified.\n'
        return 0
    fi

    local detail
    detail="$(PROOT_NO_SECCOMP=1 "$PROOT" --version 2>&1 | head -n 3)"
    rm -f "$PROOT"
    printf 'PRoot verification failed: %s\n' "${detail:-Binary verification failed}"
    return 1
}

extract_rootfs() {
    # extract_rootfs ARCHIVE DESTINATION COMPRESSION
    local archive=$1 destination=$2 compression=$3 rc=0

    if [[ "$compression" == "xz" ]] && ! command -v xz >/dev/null 2>&1; then
        err "xz is required to extract this image (install the 'xz-utils' package)."
        return 1
    fi

    # GNU tar already drops leading '/' and refuses '..' members.
    # Device nodes can't be created without root, so skip them.
    tar -xf "$archive" -C "$destination" \
        --no-same-owner \
        --anchored --exclude='./dev/*' --exclude='dev/*' || rc=$?

    if (( rc >= 2 )); then
        err "Extraction failed (tar exit code $rc)"
        return 1
    fi
    return 0
}

write_resolv() {
    # Write a usable resolv.conf inside the guest, replacing any symlink.
    local destination=$1 etc real_dest real_etc resolv
    etc="$destination/etc"
    real_dest="$(readlink -f "$destination")"

    # Never write through an /etc symlink that points outside the rootfs
    if [[ -L "$etc" ]]; then
        real_etc="$(readlink -f "$etc" 2>/dev/null || true)"
        if [[ "$real_etc" != "$real_dest"/* ]]; then
            rm -f "$etc"
        fi
    fi

    mkdir -p "$etc" 2>/dev/null
    resolv="$etc/resolv.conf"
    if [[ -L "$resolv" ]]; then
        rm -f "$resolv"
    elif [[ -e "$resolv" ]]; then
        chmod 644 "$resolv" 2>/dev/null
    fi
    if ! printf '%s' "$DEFAULT_RESOLV" > "$resolv" 2>/dev/null; then
        printf 'Warning: could not write guest resolv.conf\n'
    fi
}

# Debian 11 is End-of-Life: its packages moved to archive.debian.org
fix_eol_sources() {
    local destination=$1 f
    local -a files=()

    for f in "$destination/etc/apt/sources.list" "$destination"/etc/apt/sources.list.d/*; do
        if [[ -f "$f" && ! -L "$f" ]] && grep -Eq '(deb\.debian\.org|security\.debian\.org)' "$f" 2>/dev/null; then
            files+=("$f")
        fi
    done
    # Bullseye is EOL. Always use Debian archive repositories.
    for f in "${files[@]}"; do
        sed -i -e 's#://security\.debian\.org/debian-security#://archive.debian.org/debian-security#g' \
               -e 's#://deb\.debian\.org/debian-security#://archive.debian.org/debian-security#g' \
               -e 's#://deb\.debian\.org/debian#://archive.debian.org/debian#g' "$f"
    done
    mkdir -p "$destination/etc/apt/apt.conf.d" 2>/dev/null
    printf 'Acquire::Check-Valid-Until "false";\n' \
        > "$destination/etc/apt/apt.conf.d/99insane-archive" 2>/dev/null
    printf 'Debian 11 is end-of-life: apt now uses archive.debian.org\n'
}

harden_guest() {
    # apt drops privileges to the '_apt' user, which fails inside PRoot
    # ("setgroups ... failed" / "Method http has died unexpectedly").
    local destination=$1 conf
    conf="$destination/etc/apt/apt.conf.d"
    [[ -d "$destination/etc/apt" && ! -L "$destination/etc/apt" && ! -L "$conf" ]] || return 0
    mkdir -p "$conf" 2>/dev/null || return 0
    printf '%s\n' '// Added by INSANE HOST: apt sandbox user is not usable inside PRoot' \
        'APT::Sandbox::User "root";' > "$conf/99insane-proot" 2>/dev/null

    if [[ "$(info_get "$destination/.vps-info" os_id)" == "debian-11" ]]; then
        fix_eol_sources "$destination"
    fi
    return 0
}

# ----------------------------------------------------------------------
#  VPS actions
# ----------------------------------------------------------------------
create_vps() {
    local name=$1 os_name=$2 os_id=$3 os_url=$4

    if ! valid_name "$name"; then
        printf 'Invalid name. Use letters, numbers, dot, dash or underscore.\n'
        return
    fi

    local destination="$VPS_DIR/$name"
    local archive="$DOWNLOAD_DIR/$name.rootfs.tar"

    if [[ -e "$destination" ]]; then
        printf 'A VPS with this name already exists.\n'
        return
    fi

    box "VPS INSTALLER"
    printf 'Name: %s\n' "$name"
    printf 'OS: %s\n' "$os_name"
    printf 'Host architecture: %s\n' "$ARCH"
    printf '%s\n' "$RULE_DBL"

    local -a urls=()
    local url used_url="" os_comp="gz" n=0

    if [[ "$os_url" == "resolve:alpine" ]]; then
        printf '\nFinding the latest Alpine release...\n'
        if ! os_url="$(resolve_alpine_url)"; then
            err "Could not find the latest Alpine rootfs. Check your internet connection."
            return
        fi
        printf 'Latest: %s\n' "${os_url##*/}"
    elif [[ "$os_url" == "resolve:debian-11" ]]; then
        printf '\nFinding the latest official Debian 11 rootfs...\n'
        if ! os_url="$(resolve_debian11_url)"; then
            err "Could not find the Debian 11 cloud rootfs. Check your internet connection."
            return
        fi
        printf 'Selected: %s\n' "${os_url##*/}"
    fi

    read -r -a urls <<< "$os_url"
    for url in "${urls[@]}"; do
        n=$(( n + 1 ))
        (( ${#urls[@]} > 1 )) && printf '\nSource %d of %d\n' "$n" "${#urls[@]}"
        if download "$url" "$archive"; then
            used_url="$url"
            break
        fi
    done

    if [[ -z "$used_url" ]]; then
        err "Download failed: no working source for $os_name."
        rm -f "$archive"
        return
    fi
    case "$used_url" in
        *.xz) os_comp="xz" ;;
        *)    os_comp="gz" ;;
    esac

    mkdir -p "$destination" || { rm -f "$archive"; return; }
    printf '\nExtracting Linux filesystem...\n'

    if ! extract_rootfs "$archive" "$destination" "$os_comp"; then
        printf '\nInstallation failed.\n'
        chmod -R u+rwX "$destination" 2>/dev/null
        rm -rf "$destination"
        rm -f "$archive"
        return
    fi

    local d
    for d in root tmp dev proc sys run etc; do
        mkdir -p "$destination/$d"
    done
    chmod 1777 "$destination/tmp" 2>/dev/null

    write_resolv "$destination"

    cat > "$destination/.vps-info" <<EOF
name=$name
os=$os_name
os_id=$os_id
architecture=$ARCH
created=$(date '+%Y-%m-%d %H:%M:%S')
created_by=INSANE HOST PRoot VPS Manager $VERSION
EOF

    harden_guest "$destination"
    rm -f "$archive"

    box "🔥 VPS INSTALLED SUCCESSFULLY 🔥"
    printf 'VPS name: %s\n' "$name"
    printf 'Operating system: %s\n' "$os_name"
    printf 'Directory: %s\n' "$destination"
    printf '%s\n' "$RULE_DBL"
    printf '%s\n' "$(paint 8 1 "Powered By INSANE HOST")"
}

select_os() {
    local i choice name

    box "SELECT LINUX OS"
    for i in "${!OS_NAMES[@]}"; do
        printf ' %s %s\n' "$(paint 9 1 "[$(( i + 1 ))]")" "${OS_NAMES[i]}"
    done
    printf ' %s Back\n' "$(paint 9 1 "[0]")"
    printf '%s\n' "$RULE_DBL"

    ask "Select OS: "
    choice=$REPLY
    [[ "$choice" == "0" ]] && return
    if ! [[ "$choice" =~ ^[1-9][0-9]*$ ]] || (( choice > ${#OS_NAMES[@]} )); then
        printf 'Invalid OS selection.\n'
        return
    fi
    i=$(( choice - 1 ))

    ask "Enter VPS name (example: ubuntu1): "
    name=$REPLY
    if ! valid_name "$name"; then
        printf 'Invalid VPS name. Example: ubuntu1\n'
        return
    fi

    create_vps "$name" "${OS_NAMES[i]}" "${OS_IDS[i]}" "${OS_URLS[i]}"
}

enter_vps() {
    local name=$1

    if ! valid_name "$name"; then
        printf 'Invalid VPS name.\n'
        return
    fi

    local destination="$VPS_DIR/$name"
    if [[ ! -d "$destination" ]]; then
        printf 'VPS not found.\n'
        return
    fi

    install_proot || return

    local shell="/bin/sh"
    [[ -e "$destination/bin/bash" ]] && shell="/bin/bash"
    if [[ ! -e "$destination$shell" && ! -L "$destination$shell" ]]; then
        printf 'No supported shell found in this root filesystem.\n'
        return
    fi

    # Refresh resolv.conf so DNS works inside the guest even if the
    # host moved to systemd-resolved (which keeps a symlink at /etc/resolv.conf).
    write_resolv "$destination"
    harden_guest "$destination"

    printf "\nEntering %s. Type 'exit' to return to the manager.\n\n" "$name"

    # Let Ctrl+C reach the guest shell without killing the manager
    trap ':' INT
    (
        export HOME=/root USER=root LOGNAME=root SHELL="$shell"
        export TERM="${TERM:-xterm-256color}" PROOT_NO_SECCOMP=1
        export LANG=C.UTF-8
        export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
        "$PROOT" -0 -r "$destination" \
            -b /dev -b /proc -b /sys \
            -b /etc/resolv.conf:/etc/resolv.conf \
            -w /root "$shell" <&"$INFD"
    ) || true
    trap 'printf "\nExiting...\n"; exit 130' INT
}

list_vps() {
    local d name info size count=0 os created state

    box "VPS INSTANCES"

    for d in "$VPS_DIR"/*/; do
        [[ -d "$d" ]] || continue
        d="${d%/}"
        name="$(basename "$d")"
        info="$d/.vps-info"
        os="$(info_get "$info" os)"
        created="$(info_get "$info" created)"
        state="Installed"

        printf 'Name: %s\n' "$name"
        printf 'OS: %s\n' "${os:-Unknown}"
        printf 'Created: %s\n' "${created:-Unknown}"
        printf 'State: %s\n' "$state"
        size="$(du -sm "$d" 2>/dev/null | cut -f1)"
        printf 'Size: %s MiB\n' "${size:-0}"
        printf '%s\n' "$(paint 5 0 "$(printf '%*s' 40 '' | tr ' ' '-')")"
        count=$(( count + 1 ))
    done

    if (( count == 0 )); then
        printf 'No VPS installed.\n'
        return
    fi
    printf '%s\n' "$(paint 10 1 "Total registered VPS: $count")"
}

delete_vps() {
    local name destination

    ask "Enter VPS name: "
    name=$REPLY
    if ! valid_name "$name"; then
        printf 'Invalid VPS name.\n'
        return
    fi

    destination="$VPS_DIR/$name"
    if [[ ! -d "$destination" ]]; then
        printf 'VPS not found.\n'
        return
    fi

    ask "Delete VPS '$name' and all its data? (yes/no): "
    if [[ "${REPLY,,}" != "yes" ]]; then
        printf 'Deletion cancelled.\n'
        return
    fi

    chmod -R u+rwX "$destination" 2>/dev/null
    rm -rf "$destination"
    printf "VPS '%s' deleted.\n" "$name"
}

# ----------------------------------------------------------------------
#  Main
# ----------------------------------------------------------------------
main() {
    if [[ "$(uname -s)" != "Linux" ]]; then
        printf 'This manager requires a Linux host.\n'
        exit 1
    fi

    local missing=()
    command -v curl >/dev/null 2>&1 || missing+=("curl")
    command -v tar  >/dev/null 2>&1 || missing+=("tar")
    if (( ${#missing[@]} )); then
        printf 'Missing required tools: %s\n' "${missing[*]}"
        printf 'Install them with your package manager, e.g.: apt install %s\n' "${missing[*]}"
        exit 1
    fi

    if ! initialize 2>/dev/null; then
        printf 'Cannot create manager directories in: %s\n' "$HOME_DIR"
        printf 'Choose a directory where your account has write permission (set INSANE_HOME).\n'
        exit 1
    fi

    # Always give the cursor back, even on Ctrl+C
    trap 'printf "\033[?25h\033[0m"' EXIT
    trap 'printf "\nExiting...\n"; exit 130' INT

    show_header 1

    while true; do
        print_menu
        ask "Select: "

        case "$REPLY" in
            1) select_os; pause ;;
            2) ask "VPS name: "; enter_vps "$REPLY"; pause ;;
            3) list_vps; pause ;;
            4) delete_vps; pause ;;
            5)
                change_theme
                case $? in
                    0) show_header 1; continue ;;
                    2) ;;
                    *) pause ;;
                esac
                ;;
            6) goodbye; break ;;
            *) err "Invalid selection."; pause ;;
        esac

        show_header 0
    done
}

main "$@"

# Powered By INSANE HOST
