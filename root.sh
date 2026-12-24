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
echo "Pick a color: 1) Red 2) Green 3) Yellow 4) Blue 5) Purple 6) Cyan"
choice=""
if [ -t 0 ]; then
    read -r -t 15 -p "Color [6]: " choice || echo
fi
case "$choice" in
    1) COLOR='\033[1;31m' ;;
    2) COLOR='\033[1;32m' ;;
    3) COLOR='\033[1;33m' ;;
    4) COLOR='\033[1;34m' ;;
    5) COLOR='\033[1;35m' ;;
    *) COLOR='\033[1;36m' ;;
esac
RESET='\033[0m'

printf '%b' "$COLOR"
cat << 'LOGO'

### #   #  ####  ###  #   # #####
 #  ##  # #     #   # ##  # #    
 #  # # #  ###  ##### # # # #### 
 #  #  ##     # #   # #  ## #    
### #   # ####  #   # #   # #####

#   #  ###   #### #####
#   # #   # #       #  
##### #   #  ###    #  
#   # #   #     #   #  
#   #  ###  ####    #  
LOGO
echo "        Powered by INSANE HOST"
echo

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
