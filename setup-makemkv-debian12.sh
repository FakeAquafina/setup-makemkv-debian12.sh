#!/bin/bash
# setup-makemkv-debian12.sh
# One-shot MakeMKV + NAS mount + optional GUI for Debian 12

set -euo pipefail

########################################
#        INTERACTIVE CONFIG INPUT      #
########################################

echo "=== MakeMKV + NAS setup on Debian 12 ==="
echo

# NAS IP
while [[ -z "${NAS_IP:-}" ]]; do
  read -rp "Enter NAS IP (e.g. 192.168.1.39): " NAS_IP
done

# NAS share name
while [[ -z "${NAS_SHARE:-}" ]]; do
  read -rp "Enter NAS share name (e.g. Jellyfin): " NAS_SHARE
done

# NAS mount point (optional, default /mnt/media)
read -rp "Enter local mount point for NAS [/mnt/media]: " NAS_MOUNT_POINT
NAS_MOUNT_POINT="${NAS_MOUNT_POINT:-/mnt/media}"

# NAS username
while [[ -z "${NAS_USER:-}" ]]; do
  read -rp "Enter NAS username: " NAS_USER
done

# NAS password (hidden)
if [[ -z "${NAS_PASS:-}" ]]; then
  read -rsp "Enter NAS password for user '${NAS_USER}' (input hidden): " NAS_PASS
  echo
fi

# GUI install?
read -rp "Install GUI? (yes/no) [yes]: " INSTALL_GUI
INSTALL_GUI="${INSTALL_GUI:-yes}"
INSTALL_GUI="$(echo "${INSTALL_GUI}" | tr '[:upper:]' '[:lower:]')"

# GUI type if GUI enabled
GUI_TYPE=""
if [[ "${INSTALL_GUI}" == "yes" ]]; then
  read -rp "GUI type? (vnc/xrdp) [vnc]: " GUI_TYPE
  GUI_TYPE="${GUI_TYPE:-vnc}"
  GUI_TYPE="$(echo "${GUI_TYPE}" | tr '[:upper:]' '[:lower:]')"
  if [[ "${GUI_TYPE}" != "vnc" && "${GUI_TYPE}" != "xrdp" ]]; then
    echo "Unknown GUI type '${GUI_TYPE}', defaulting to 'vnc'."
    GUI_TYPE="vnc"
  fi
else
  GUI_TYPE="none"
fi

# Fixed stuff
MAKEMKV_VER="1.18.2"
NAS_CREDS_FILE="/etc/creds-nas"

echo
echo "=== Summary ==="
echo "NAS IP:            ${NAS_IP}"
echo "NAS share:         ${NAS_SHARE}"
echo "Mount point:       ${NAS_MOUNT_POINT}"
echo "NAS user:          ${NAS_USER}"
echo "Install GUI:       ${INSTALL_GUI}"
echo "GUI type:          ${GUI_TYPE}"
echo "MakeMKV version:   ${MAKEMKV_VER}"
echo

########################################
#         Install base packages        #
########################################

echo ">>> Updating APT and installing base packages..."
apt update
apt install -y \
  build-essential pkg-config libc6-dev libssl-dev libexpat1-dev \
  libavcodec-dev libgl1-mesa-dev ffmpeg wget qtbase5-dev qt5-qmake \
  zlib1g-dev cifs-utils smbclient

########################################
#           Install MakeMKV            #
########################################

echo ">>> Downloading MakeMKV ${MAKEMKV_VER}..."
cd /tmp
BIN_TAR="makemkv-bin-${MAKEMKV_VER}.tar.gz"
OSS_TAR="makemkv-oss-${MAKEMKV_VER}.tar.gz"
BASE_URL="https://www.makemkv.com/download"

wget -q "${BASE_URL}/${OSS_TAR}"
wget -q "${BASE_URL}/${BIN_TAR}"

echo ">>> Extracting MakeMKV archives..."
tar xf "${OSS_TAR}"
tar xf "${BIN_TAR}"

echo ">>> Building and installing makemkv-oss..."
cd "makemkv-oss-${MAKEMKV_VER}"
./configure
make -j"$(nproc)"
make install

echo ">>> Building and installing makemkv-bin..."
cd "/tmp/makemkv-bin-${MAKEMKV_VER}"
make -j"$(nproc)"
make install

echo ">>> Cleaning up temporary files..."
rm -rf "/tmp/makemkv-oss-${MAKEMKV_VER}" "/tmp/makemkv-bin-${MAKEMKV_VER}" "/tmp/${OSS_TAR}" "/tmp/${BIN_TAR}"

echo ">>> MakeMKV ${MAKEMKV_VER} installed (makemkv / makemkvcon)."

########################################
#          Mount NAS via CIFS          #
########################################

echo ">>> Creating NAS mount point at ${NAS_MOUNT_POINT} (if missing)..."
mkdir -p "${NAS_MOUNT_POINT}"

echo ">>> Creating NAS credentials file at ${NAS_CREDS_FILE}..."
cat > "${NAS_CREDS_FILE}" <<EOF
username=${NAS_USER}
password=${NAS_PASS}
EOF
chmod 600 "${NAS_CREDS_FILE}"

echo ">>> Adding CIFS mount to /etc/fstab (if not already present)..."
FSTAB_LINE="//${NAS_IP}/${NAS_SHARE} ${NAS_MOUNT_POINT} cifs credentials=${NAS_CREDS_FILE},vers=3.0,sec=ntlmssp,iocharset=utf8,file_mode=0777,dir_mode=0777 0 0"
grep -qF "${FSTAB_LINE}" /etc/fstab || echo "${FSTAB_LINE}" >> /etc/fstab

echo ">>> Mounting NAS share..."
mount -a || echo "WARNING: mount -a reported an error. Check NAS_IP/NAS_SHARE/NAS_USER."

echo ">>> Checking NAS mount:"
df -h "${NAS_MOUNT_POINT}" || echo "WARNING: NAS mount may have failed. Check credentials and NAS settings."

# Ensure rips directory exists
mkdir -p "${NAS_MOUNT_POINT}/rips"

########################################
#         Optional GUI setup           #
########################################

if [[ "${INSTALL_GUI}" == "yes" ]]; then
  echo ">>> Installing minimal XFCE desktop..."
  apt install -y xfce4 xfce4-goodies

  if [[ "${GUI_TYPE}" == "vnc" ]]; then
    echo ">>> Installing TightVNC server..."
    apt install -y tightvncserver
    echo
    echo "To start VNC later, run:  vncserver :1"
    echo "Then connect to:          <VM-IP>:5901"
  elif [[ "${GUI_TYPE}" == "xrdp" ]]; then
    echo ">>> Installing XRDP..."
    apt install -y xrdp
    systemctl enable --now xrdp
    echo "XRDP ready. Use Windows Remote Desktop to connect to this VM's IP."
  fi
else
  echo ">>> Skipping GUI install."
fi

########################################
#            Final message             #
########################################

cat <<EOF

========================================
Setup complete.

- MakeMKV installed:
    GUI: makemkv
    CLI: makemkvcon

- NAS share:
    Mounted at: ${NAS_MOUNT_POINT}
    Rips folder: ${NAS_MOUNT_POINT}/rips

Example CLI rip command:
    makemkvcon mkv dev:/dev/sr0 all ${NAS_MOUNT_POINT}/rips

If you enabled GUI with VNC:
    1) Start VNC with:  vncserver :1
    2) Connect to:      <VM-IP>:5901 using a VNC viewer

If you enabled GUI with XRDP:
    1) Use Windows Remote Desktop
    2) Connect to:      <VM-IP>
========================================
EOF
