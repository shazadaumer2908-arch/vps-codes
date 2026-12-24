#!/bin/bash
set -Eeuo pipefail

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

ROOTFS_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/20.04/release/ubuntu-base-20.04.4-base-${ARCH_ALT}.tar.gz"

PROOT_URL="https://raw.githubusercontent.com/foxytouxxx/freeroot/main/proot-${ARCH}"

# ---- INSANE HOST branding and color changer ----
THEME_FILE="$ROOTFS_DIR/.insane_theme"
RESET='\033[0m'

apply_theme() {
    case "$1" in
        blue)  SHADES=(87 51 45 39 33) ;;
        green) SHADES=(118 83 82 47 46) ;;
        fire)  SHADES=(227 226 220 214 208) ;;
        *)     SHADES=(213 207 171 165 164) ;;
    esac
    COLOR="\033[1;38;5;${SHADES[0]}m"
}

saved="${INSANE_THEME:-}"
if [ -z "$saved" ] && [ -f "$THEME_FILE" ]; then
    read -r saved < "$THEME_FILE" || true
fi
apply_theme "$saved"

ART=(
    '  ___ _   _ ____    _    _   _ _____   _   _  ___  ____ _____'
    ' |_ _| \ | / ___|  / \  | \ | | ____| | | | |/ _ \/ ___|_   _|'
    '  | ||  \| \___ \ / _ \ |  \| |  _|   | |_| | | | \___ \ | |'
    '  | || |\  |___) / ___ \| |\  | |___  |  _  | |_| |___) || |'
    ' |___|_| \_|____/_/   \_\_| \_|_____| |_| |_|\___/|____/ |_|'
)
show_logo() {
    echo
    for i in "${!ART[@]}"; do
        printf '\033[1;38;5;%sm%s\033[0m\n' "${SHADES[$i]}" "${ART[$i]}"
    done
    printf '%b\n' "$COLOR"
    echo "          💫 POWERED BY : INSANE HOST ✨"
    echo
}
show_logo

echo "============================================"
echo "       FOX YTOUX UBUNTU PROOT INSTALLER"
echo "============================================"
echo "Architecture: $ARCH"
echo "Rootfs: $ROOTFS_DIR"
echo
printf '%b' "$RESET"

# Check download utilities
for cmd in wget tar gzip; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: $cmd is missing."
        exit 1
    fi
done

# Check whether Ubuntu is already installed correctly
if [ ! -x "$ROOTFS_DIR/bin/sh" ] || [ ! -x "$ROOTFS_DIR/usr/local/bin/proot" ]; then

    echo "Ubuntu rootfs is missing or incomplete."
    echo "Installing Ubuntu 20.04..."

    rm -f "$ROOTFS_DIR/.installed"

    TMP_ARCHIVE="/tmp/ubuntu-rootfs-${ARCH}.tar.gz"
    rm -f "$TMP_ARCHIVE"

    echo "Downloading Ubuntu rootfs..."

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

    # Verify essential Ubuntu directories
    if [ ! -x "$ROOTFS_DIR/bin/sh" ]; then
        echo "ERROR: /bin/sh is still missing after extraction."
        echo "Checking extracted files:"
        ls -la "$ROOTFS_DIR/bin" 2>/dev/null || true
        exit 1
    fi

    echo "Ubuntu rootfs extracted successfully."
fi

# Create required directories
mkdir -p \
    "$ROOTFS_DIR/root" \
    "$ROOTFS_DIR/tmp" \
    "$ROOTFS_DIR/etc" \
    "$ROOTFS_DIR/usr/local/bin"

# Download PRoot if missing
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

# Configure DNS
if [ -e /etc/resolv.conf ]; then
    cp /etc/resolv.conf "$ROOTFS_DIR/etc/resolv.conf"
else
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' \
        > "$ROOTFS_DIR/etc/resolv.conf"
fi

# Verify installation before creating marker
if [ ! -x "$ROOTFS_DIR/bin/sh" ]; then
    echo "ERROR: Ubuntu shell not found."
    exit 1
fi

if [ ! -d "$ROOTFS_DIR/root" ]; then
    echo "ERROR: Root directory missing."
    exit 1
fi

touch "$ROOTFS_DIR/.installed"

printf '%b' "$COLOR"
echo
echo "============================================"
echo "       UBUNTU INSTALLATION COMPLETED"
echo "============================================"
echo "Starting Ubuntu..."
echo
printf '%b' "$RESET"

# ---- INSANE HOST menu ----
while [ -t 0 ]; do
    printf '%b' "$COLOR"
    echo "1) Start Ubuntu"
    echo "2) Change theme"
    echo "3) Exit"
    printf '%b' "$RESET"
    read -r -p "Choose [1]: " option || break
    case "$option" in
        ""|1) break ;;
        2)
            echo "1) Violet  2) Blue  3) Green  4) Fire"
            read -r -p "Theme: " pick || break
            case "$pick" in
                1) name=violet ;;
                2) name=blue ;;
                3) name=green ;;
                4) name=fire ;;
                *) echo "Invalid choice."; continue ;;
            esac
            apply_theme "$name"
            echo "$name" > "$THEME_FILE" || echo "Could not save theme."
            show_logo
            ;;
        3) exit 0 ;;
        *) echo "Invalid choice." ;;
    esac
done

# Launch Ubuntu using PRoot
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
