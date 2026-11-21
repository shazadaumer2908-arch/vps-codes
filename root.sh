```bash
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
#                    INSANE HOST
#              INSANE HOST DEVELOPMENT
#                  ULTIMATE EDITION
# ==========================================================

# -------------------- COLORS ------------------------------

if [[ -t 1 ]]; then
    GREEN='\033[1;32m'
    GOLD='\033[1;33m'
    WHITE='\033[1;37m'
    GRAY='\033[0;90m'
    BOLD='\033[1m'
    RESET='\033[0m'
else
    GREEN=''
    GOLD=''
    WHITE=''
    GRAY=''
    BOLD=''
    RESET=''
fi

show_logo() {
    printf "${GREEN}${BOLD}"
    cat <<'EOF'
██╗███╗   ██╗███████╗ █████╗ ███╗   ██╗███████╗
██║████╗  ██║██╔════╝██╔══██╗████╗  ██║██╔════╝
██║██╔██╗ ██║███████╗███████║██╔██╗ ██║█████╗
██║██║╚██╗██║╚════██║╚══██╔══╝██║╚██╗██║██╔══╝
██║██║ ╚████║███████║██║  ██║██║ ╚████║███████╗
╚═╝╚═╝  ╚═══╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝╚══════╝
EOF
    printf "${GOLD}"
    cat <<'EOF'

██╗  ██╗ ██████╗ ███████╗████████╗
██║  ██║██╔═══██╗██╔════╝╚══██╔══╝
███████║██║   ██║███████╗   ██║
██╔══██║██║   ██║╚════██║   ██║
██║  ██║╚██████╔╝███████║   ██║
╚═╝  ╚═╝ ╚═════╝ ╚══════╝   ╚═╝
EOF
    printf "${RESET}\n"
    printf "${WHITE}${BOLD}       INSANE HOST DEVELOPMENT${RESET}\n"
    printf "${GOLD}          Developed by INSANE HOST${RESET}\n"
    printf "${GRAY}    Credits: INSANE HOST Development Team${RESET}\n\n"
}

show_logo

ROOTFS_DIR="$(pwd -P)"
ARCH="$(uname -m)"
MAX_RETRIES=5

case "$ARCH" in
    x86_64)
        ARCH_ALT="amd64"
        ;;
    aarch64)
        ARCH_ALT="arm64"
        ;;
    *)
        echo "Unsupported architecture: $ARCH"
        exit 1
        ;;
esac

ROOTFS_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04-base-${ARCH_ALT}.tar.gz"

PROOT_URL="https://raw.githubusercontent.com/foxytouxxx/freeroot/main/proot-${ARCH}"

echo "============================================"
echo "       FOX YTOUX UBUNTU PROOT INSTALLER"
echo "============================================"
echo "Architecture: $ARCH"
echo "Ubuntu Version: 24.04 LTS"
echo "Rootfs: $ROOTFS_DIR"
echo

for cmd in wget tar gzip; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: $cmd is missing."
        exit 1
    fi
done

if [ ! -x "$ROOTFS_DIR/bin/sh" ] || [ ! -x "$ROOTFS_DIR/usr/local/bin/proot" ]; then

    echo "Ubuntu rootfs is missing or incomplete."
    echo "Installing Ubuntu 24.04..."

    rm -f "$ROOTFS_DIR/.installed"

    TMP_ARCHIVE="/tmp/ubuntu-rootfs-${ARCH}.tar.gz"
    rm -f "$TMP_ARCHIVE"

    echo "Downloading Ubuntu 24.04 rootfs..."

    wget \
        --tries="$MAX_RETRIES" \
        --timeout=30 \
        --waitretry=3 \
        --no-hsts \
        -O "$TMP_ARCHIVE" \
        "$ROOTFS_URL"

    if [ ! -s "$TMP_ARCHIVE" ]; then
        echo "ERROR: Ubuntu download failed."
        exit 1
    fi

    echo "Checking Ubuntu archive..."

    if ! gzip -t "$TMP_ARCHIVE"; then
        echo "ERROR: Ubuntu archive is corrupted."
        rm -f "$TMP_ARCHIVE"
        exit 1
    fi

    echo "Extracting Ubuntu rootfs..."

    tar -xzf "$TMP_ARCHIVE" -C "$ROOTFS_DIR"

    rm -f "$TMP_ARCHIVE"

    if [ ! -x "$ROOTFS_DIR/bin/sh" ]; then
        echo "ERROR: /bin/sh is still missing after extraction."
        echo "Checking extracted files:"
        ls -la "$ROOTFS_DIR/bin" 2>/dev/null || true
        exit 1
    fi

    echo "Ubuntu 24.04 rootfs extracted successfully."
fi

mkdir -p \
    "$ROOTFS_DIR/root" \
    "$ROOTFS_DIR/tmp" \
    "$ROOTFS_DIR/etc" \
    "$ROOTFS_DIR/usr/local/bin"

if [ ! -x "$ROOTFS_DIR/usr/local/bin/proot" ]; then

    echo "Downloading PRoot..."

    wget \
        --tries="$MAX_RETRIES" \
        --timeout=30 \
        --waitretry=3 \
        --no-hsts \
        -O "$ROOTFS_DIR/usr/local/bin/proot" \
        "$PROOT_URL"

    chmod 755 "$ROOTFS_DIR/usr/local/bin/proot"

    if [ ! -x "$ROOTFS_DIR/usr/local/bin/proot" ]; then
        echo "ERROR: PRoot installation failed."
        exit 1
    fi
fi

if [ -e /etc/resolv.conf ]; then
    cp /etc/resolv.conf "$ROOTFS_DIR/etc/resolv.conf"
else
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' \
        > "$ROOTFS_DIR/etc/resolv.conf"
fi

if [ ! -x "$ROOTFS_DIR/bin/sh" ]; then
    echo "ERROR: Ubuntu shell not found."
    exit 1
fi

if [ ! -d "$ROOTFS_DIR/root" ]; then
    echo "ERROR: Root directory missing."
    exit 1
fi

touch "$ROOTFS_DIR/.installed"

echo
echo "============================================"
echo "       UBUNTU 24.04 INSTALLATION COMPLETED"
echo "============================================"
echo "Starting Ubuntu..."
echo

exec "$ROOTFS_DIR/usr/local/bin/proot" \
    --rootfs="$ROOTFS_DIR" \
    -0 \
    -w /root \
    -b /dev \
    -b /sys \
    -b /proc \
    -b /etc/resolv.conf \
    --kill-on-exit \
    /bin/sh -l
```
