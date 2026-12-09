#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
#  SKYYY NODE — GITHUB ONE-LINE FULL AUTO-INSTALLER (Debian 12/13 & Ubuntu)
# ==============================================================================
#  One-line GitHub install command:
#    curl -fsSL https://raw.githubusercontent.com/<USER>/<REPO>/main/install.sh | sudo bash
#
#  Or non-interactive with flags:
#    curl -fsSL https://raw.githubusercontent.com/<USER>/<REPO>/main/install.sh | \
#      sudo bash -s -- --repo https://github.com/<USER>/<REPO>.git --public
#
#  Flags:
#    --repo=<URL or user/repo>   GitHub repository URL to clone/update
#    --branch=<branch>           Git branch (default: main)
#    --dir=<path>                Install directory (default: /opt/skyyy-node)
#    --public                    Bind 0.0.0.0:3000 + open UFW Minecraft ports
#    --local                     Bind 127.0.0.1:3000 (localhost + Playit.gg)
#    --domain=<domain>           Optional Nginx reverse proxy domain name
#    --admin-email=<email>       Bootstrap admin Google email (default: wfz.vishal@gmail.com)
#    --skip-docker               Skip optional Docker installation
#    --yes                       Non-interactive defaults
# ==============================================================================

REPO_URL="${SKYYY_REPO:-}"
BRANCH="${SKYYY_BRANCH:-main}"
INSTALL_DIR="${SKYYY_INSTALL_DIR:-/opt/skyyy-node}"
MODE=""
DOMAIN_NAME=""
ADMIN_EMAIL_VAL="${ADMIN_EMAIL:-wfz.vishal@gmail.com}"
SKIP_DOCKER=false
AUTO_YES=false

for arg in "$@"; do
  case "${arg}" in
    --repo=*) REPO_URL="${arg#*=}" ;;
    --branch=*) BRANCH="${arg#*=}" ;;
    --dir=*) INSTALL_DIR="${arg#*=}" ;;
    --domain=*) DOMAIN_NAME="${arg#*=}" ;;
    --admin-email=*) ADMIN_EMAIL_VAL="${arg#*=}" ;;
    --public) MODE="public" ;;
    --local) MODE="local" ;;
    --skip-docker) SKIP_DOCKER=true ;;
    --yes|-y) AUTO_YES=true ;;
    -h|--help)
      sed -n '4,24p' "$0" 2>/dev/null || echo "Run with: sudo bash install.sh --repo=user/repo --public"
      exit 0
      ;;
  esac
done

# Support `--repo <value>` (space-separated) as well
ARGS=("$@")
for ((i=0; i<${#ARGS[@]}; i++)); do
  case "${ARGS[$i]}" in
    --repo)
      if (( i + 1 < ${#ARGS[@]} )); then REPO_URL="${ARGS[$((i+1))]}"; fi
      ;;
    --branch)
      if (( i + 1 < ${#ARGS[@]} )); then BRANCH="${ARGS[$((i+1))]}"; fi
      ;;
    --dir)
      if (( i + 1 < ${#ARGS[@]} )); then INSTALL_DIR="${ARGS[$((i+1))]}"; fi
      ;;
    --domain)
      if (( i + 1 < ${#ARGS[@]} )); then DOMAIN_NAME="${ARGS[$((i+1))]}"; fi
      ;;
    --admin-email)
      if (( i + 1 < ${#ARGS[@]} )); then ADMIN_EMAIL_VAL="${ARGS[$((i+1))]}"; fi
      ;;
  esac
done

normalize_repo_url() {
  local raw="$1"
  raw="$(echo "${raw}" | xargs)"
  if [[ -z "${raw}" ]]; then
    echo ""
    return
  fi
  # Convert raw.githubusercontent.com/<user>/<repo>/<branch>/install.sh if pasted
  if [[ "${raw}" =~ ^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/ ]]; then
    echo "https://github.com/${BASH_REMATCH[1]}/${BASH_REMATCH[2]}.git"
    return
  fi
  # Convert user/repo shorthand into full GitHub HTTPS URL
  if [[ "${raw}" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
    echo "https://github.com/${raw}.git"
    return
  fi
  echo "${raw}"
}

echo ""
echo "======================================================================"
echo "  SKYYY NODE — One-Line GitHub Full Panel + Minecraft Installer"
echo "======================================================================"

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] Please run this installer as root / sudo:"
  echo "  curl -fsSL <RAW_INSTALL_SH_URL> | sudo bash"
  exit 1
fi

if [[ ! -f /etc/os-release ]]; then
  echo "[ERROR] /etc/os-release missing. Supported OS: Debian 12/13 or Ubuntu 22.04/24.04."
  exit 1
fi
# shellcheck source=/dev/null
source /etc/os-release
echo "[1/9] Detected OS      : ${PRETTY_NAME:-${ID:-Linux}} ($(uname -m))"
if [[ "${ID:-}" != "debian" && "${ID:-}" != "ubuntu" ]]; then
  echo "[WARN] Tested primarily on Debian & Ubuntu; attempting APT setup anyway..."
fi

# Detect if running from an already cloned local project directory
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

LOCAL_SOURCE_DIR=""
if [[ -n "${SCRIPT_DIR}" && -f "${SCRIPT_DIR}/package.json" && -f "${SCRIPT_DIR}/server.ts" ]]; then
  LOCAL_SOURCE_DIR="${SCRIPT_DIR}"
elif [[ -f "$(pwd)/package.json" && -f "$(pwd)/server.ts" ]]; then
  LOCAL_SOURCE_DIR="$(pwd)"
fi

# Ask via /dev/tty if piped through curl | sudo bash without --repo
if [[ -z "${LOCAL_SOURCE_DIR}" && -z "${REPO_URL}" ]]; then
  if [[ -r /dev/tty ]]; then
    echo ""
    echo "Enter your GitHub repository URL or shorthand (e.g. username/skyyy-node):"
    read -r -p "GitHub Repo: " TTY_REPO < /dev/tty || true
    REPO_URL="${TTY_REPO}"
  fi
fi

REPO_URL="$(normalize_repo_url "${REPO_URL}")"

if [[ -z "${LOCAL_SOURCE_DIR}" && -z "${REPO_URL}" ]]; then
  echo "[ERROR] No GitHub repo URL provided and script was not run inside a cloned repo."
  echo "Run with:"
  echo "  curl -fsSL https://raw.githubusercontent.com/<USER>/<REPO>/main/install.sh | sudo bash -s -- --repo <USER>/<REPO>"
  exit 1
fi

if [[ -z "${MODE}" ]]; then
  if [[ "${AUTO_YES}" == "true" ]]; then
    MODE="public"
  elif [[ -r /dev/tty ]]; then
    echo ""
    echo "Select Network Binding Mode:"
    echo "  1) Public / VPS / LAN (binds 0.0.0.0:3000 + UFW Minecraft ports) [Recommended]"
    echo "  2) Localhost Only     (binds 127.0.0.1:3000 + Playit.gg tunnel, no public IP needed)"
    read -r -p "Choose [1/2] (default 1): " MODE_CHOICE < /dev/tty || true
    if [[ "${MODE_CHOICE}" == "2" ]]; then
      MODE="local"
    else
      MODE="public"
    fi
  else
    MODE="public"
  fi
fi

echo "[2/9] Network Mode     : ${MODE}"
echo "      Install Path     : ${INSTALL_DIR}"
echo "      Bootstrap Admin  : ${ADMIN_EMAIL_VAL}"

export DEBIAN_FRONTEND=noninteractive
echo "[3/9] Installing base Linux packages (git, curl, openssl, jq, screen, unzip)..."
apt-get update -y
apt-get install -y curl wget ca-certificates gnupg lsb-release openssl git unzip tar screen jq

echo "[4/9] Checking / Installing Node.js 22 LTS..."
NEED_NODE=false
if ! command -v node >/dev/null 2>&1; then
  NEED_NODE=true
else
  NODE_MAJOR="$(node -v | cut -d. -f1 | tr -d v || echo 0)"
  if (( NODE_MAJOR < 22 )); then
    NEED_NODE=true
  fi
fi
if [[ "${NEED_NODE}" == "true" ]]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi
echo "      -> Node.js $(node -v) | npm $(npm -v)"

echo "[5/9] Installing Real Minecraft Java Runtimes (Java 21 + Java 17)..."
apt-get install -y openjdk-21-jre-headless || true
mkdir -p /etc/apt/keyrings
if curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public -o /tmp/adoptium.asc 2>/dev/null; then
  gpg --dearmor --yes -o /etc/apt/keyrings/adoptium.gpg /tmp/adoptium.asc
  rm -f /tmp/adoptium.asc
  CODENAME="${VERSION_CODENAME:-bookworm}"
  if [[ "${ID:-debian}" == "debian" && "${CODENAME}" == "trixie" ]]; then
    CODENAME="bookworm"
  fi
  echo "deb [signed-by=/etc/apt/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb ${CODENAME} main" > /etc/apt/sources.list.d/adoptium.list
  apt-get update -y || true
  apt-get install -y temurin-21-jre temurin-17-jre || apt-get install -y openjdk-17-jre-headless || true
fi
if command -v java >/dev/null 2>&1; then
  echo "      -> Java Ready: $(java -version 2>&1 | head -n 1)"
else
  echo "[WARN] java binary not in PATH yet; panel will inspect /usr/lib/jvm."
fi

echo "[6/9] Installing Playit.gg Tunnel Agent (supports no-port-forward multiplayer)..."
if ! command -v playit >/dev/null 2>&1; then
  mkdir -p /etc/apt/trusted.gpg.d
  if curl -SsL https://playit-cloud.github.io/ppa/key.gpg | gpg --dearmor --yes -o /etc/apt/trusted.gpg.d/playit.gpg 2>/dev/null; then
    echo "deb [signed-by=/etc/apt/trusted.gpg.d/playit.gpg] https://playit-cloud.github.io/ppa/data ./" > /etc/apt/sources.list.d/playit-cloud.list
    apt-get update -y || true
    apt-get install -y playit || echo "[WARN] Playit apt install skipped; inbuilt Playit downloader remains available."
  fi
else
  echo "      -> Playit already installed."
fi

if [[ "${SKIP_DOCKER}" == "false" ]] && ! command -v docker >/dev/null 2>&1; then
  echo "      Checking optional Docker Engine (skips cleanly inside unprivileged LXC/containers)..."
  apt-get install -y docker.io >/dev/null 2>&1 || true
  systemctl enable --now docker >/dev/null 2>&1 || true
fi

echo "[7/9] Fetching / Updating Full SKYYY NODE Panel Source..."
mkdir -p "${INSTALL_DIR}"

if [[ -n "${REPO_URL}" ]]; then
  if [[ -d "${INSTALL_DIR}/.git" ]]; then
    echo "      Updating existing git clone in ${INSTALL_DIR} (preserving data/ and .env)..."
    git -C "${INSTALL_DIR}" fetch --all --prune
    git -C "${INSTALL_DIR}" checkout "${BRANCH}" || git -C "${INSTALL_DIR}" checkout -b "${BRANCH}" "origin/${BRANCH}"
    git -C "${INSTALL_DIR}" reset --hard "origin/${BRANCH}"
  else
    # Clean directory excluding existing .env or data if present
    TMP_BACKUP="/tmp/skyyy_preserve_$(date +%s)"
    mkdir -p "${TMP_BACKUP}"
    [[ -f "${INSTALL_DIR}/.env" ]] && cp -a "${INSTALL_DIR}/.env" "${TMP_BACKUP}/.env"
    [[ -d "${INSTALL_DIR}/data" ]] && cp -a "${INSTALL_DIR}/data" "${TMP_BACKUP}/data"
    rm -rf "${INSTALL_DIR}"
    git clone --branch "${BRANCH}" --depth 1 "${REPO_URL}" "${INSTALL_DIR}"
    [[ -f "${TMP_BACKUP}/.env" ]] && cp -a "${TMP_BACKUP}/.env" "${INSTALL_DIR}/.env"
    [[ -d "${TMP_BACKUP}/data" ]] && cp -a "${TMP_BACKUP}/data" "${INSTALL_DIR}/data"
    rm -rf "${TMP_BACKUP}"
  fi
elif [[ -n "${LOCAL_SOURCE_DIR}" ]]; then
  if [[ "${LOCAL_SOURCE_DIR}" != "${INSTALL_DIR}" ]]; then
    echo "      Copying local panel source to ${INSTALL_DIR}..."
    mkdir -p "${INSTALL_DIR}"
    cp -a "${LOCAL_SOURCE_DIR}/." "${INSTALL_DIR}/"
  fi
fi

if [[ ! -f "${INSTALL_DIR}/package.json" || ! -f "${INSTALL_DIR}/server.ts" ]]; then
  echo "[ERROR] Invalid repository: package.json or server.ts missing in ${INSTALL_DIR}."
  exit 1
fi

mkdir -p "${INSTALL_DIR}/data/servers" "${INSTALL_DIR}/data/backups" "${INSTALL_DIR}/data/uploads"

echo "[8/9] Installing NPM Dependencies & Building Frontend (Vite + React + Tailwind)..."
cd "${INSTALL_DIR}"
npm ci --no-audit --no-fund || npm install --no-audit --no-fund
npm run build

# Configure .env only if missing (never clobber user secrets or themes)
if [[ ! -f "${INSTALL_DIR}/.env" ]]; then
  SESSION_SEC="$(openssl rand -hex 32)"
  AGENT_TOK="skn_$(openssl rand -hex 24)"
  DETECTED_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"

  if [[ "${MODE}" == "local" ]]; then
    BIND_HOST="127.0.0.1"
    PUBLIC_HOST="127.0.0.1"
    APP_URL_VAL="http://127.0.0.1:3000"
  else
    BIND_HOST="0.0.0.0"
    PUBLIC_HOST="${DOMAIN_NAME:-${DETECTED_IP:-127.0.0.1}}"
    if [[ -n "${DOMAIN_NAME}" ]]; then
      APP_URL_VAL="https://${DOMAIN_NAME}"
    else
      APP_URL_VAL="http://${PUBLIC_HOST}:3000"
    fi
  fi

  cat > "${INSTALL_DIR}/.env" <<EOF
NODE_ENV=production
PORT=3000
BIND_HOST=${BIND_HOST}
PUBLIC_SERVER_HOST=${PUBLIC_HOST}
APP_URL=${APP_URL_VAL}
ADMIN_EMAIL=${ADMIN_EMAIL_VAL}
SESSION_SECRET=${SESSION_SEC}
NODE_AGENT_TOKEN=${AGENT_TOK}
MC_SERVERS_ROOT=${INSTALL_DIR}/data/servers
MC_BACKUPS_ROOT=${INSTALL_DIR}/data/backups

# Optional SMTP Settings (for email verification links directly to user inboxes):
# SMTP_HOST=smtp.gmail.com
# SMTP_PORT=587
# SMTP_USER=your-email@gmail.com
# SMTP_PASS=your-16-char-app-password
# SMTP_FROM="SKYYY NODE <your-email@gmail.com>"
EOF
  chmod 600 "${INSTALL_DIR}/.env"
  echo "      -> Created ${INSTALL_DIR}/.env"
else
  echo "      -> Existing .env preserved."
fi

echo "[9/9] Setting Up Systemd Service, Firewall, CLI & Optional Domain Proxy..."
NODE_BIN="$(command -v node)"
if "${NODE_BIN}" -e "process.exit(process.features?.typescript ? 0 : 1)" >/dev/null 2>&1; then
  SERVER_EXEC="${NODE_BIN} ${INSTALL_DIR}/server.ts"
else
  SERVER_EXEC="${INSTALL_DIR}/node_modules/.bin/tsx ${INSTALL_DIR}/server.ts"
fi

cat > /etc/systemd/system/skyyy-panel.service <<EOF
[Unit]
Description=SKYYY NODE Hosting Panel & Real Minecraft Server Engine
After=network.target

[Service]
Type=simple
WorkingDirectory=${INSTALL_DIR}
ExecStart=${SERVER_EXEC}
Restart=always
RestartSec=3
LimitNOFILE=65536
EnvironmentFile=${INSTALL_DIR}/.env

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now skyyy-panel.service

# Optional Nginx Reverse Proxy if --domain= was provided
if [[ -n "${DOMAIN_NAME}" ]]; then
  apt-get install -y nginx certbot python3-certbot-nginx || true
  cat > /etc/nginx/sites-available/skyyy-node.conf <<EOF
server {
    listen 80;
    server_name ${DOMAIN_NAME};
    client_max_body_size 128M;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
  ln -sf /etc/nginx/sites-available/skyyy-node.conf /etc/nginx/sites-enabled/skyyy-node.conf
  rm -f /etc/nginx/sites-enabled/default
  nginx -t && systemctl reload nginx || true
fi

# Open firewall ports cleanly on public VPS
if [[ "${MODE}" == "public" ]] && command -v ufw >/dev/null 2>&1; then
  ufw allow 22/tcp >/dev/null 2>&1 || true
  ufw allow 3000/tcp >/dev/null 2>&1 || true
  ufw allow 25565:25664/tcp >/dev/null 2>&1 || true
  if [[ -n "${DOMAIN_NAME}" ]]; then
    ufw allow 80/tcp >/dev/null 2>&1 || true
    ufw allow 443/tcp >/dev/null 2>&1 || true
  fi
fi

# Install handy management CLI `/usr/local/bin/skyyy-node`
cat > /usr/local/bin/skyyy-node <<EOF
#!/usr/bin/env bash
set -euo pipefail
case "\${1:-status}" in
  status)  systemctl status skyyy-panel.service --no-pager ;;
  logs)    journalctl -u skyyy-panel.service -f ;;
  restart) systemctl restart skyyy-panel.service && echo "Restarted SKYYY NODE." ;;
  stop)    systemctl stop skyyy-panel.service && echo "Stopped SKYYY NODE." ;;
  update)
    if [[ -d "${INSTALL_DIR}/.git" ]]; then
      git -C "${INSTALL_DIR}" pull --ff-only
      cd "${INSTALL_DIR}" && npm ci --no-audit --no-fund && npm run build
      systemctl restart skyyy-panel.service
      echo "Updated and restarted SKYYY NODE cleanly!"
    else
      echo "Not a git clone; re-run install.sh with --repo=<USER>/<REPO> to update."
    fi
    ;;
  env)     nano "${INSTALL_DIR}/.env" ;;
  *)       echo "Usage: skyyy-node {status|logs|restart|stop|update|env}" ;;
esac
EOF
chmod +x /usr/local/bin/skyyy-node

PANEL_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || echo "127.0.0.1")"
if [[ "${MODE}" == "local" ]]; then
  PANEL_URL_DISPLAY="http://127.0.0.1:3000"
elif [[ -n "${DOMAIN_NAME}" ]]; then
  PANEL_URL_DISPLAY="http://${DOMAIN_NAME} (and http://${PANEL_IP}:3000)"
else
  PANEL_URL_DISPLAY="http://${PANEL_IP}:3000"
fi

echo ""
echo "======================================================================"
echo "  SKYYY NODE INSTALLATION COMPLETE!"
echo "======================================================================"
echo "  Panel Status     : $(systemctl is-active skyyy-panel.service || echo 'starting')"
echo "  Open Panel       : ${PANEL_URL_DISPLAY}"
echo "  Install Folder   : ${INSTALL_DIR}"
echo "  Bootstrap Admin  : ${ADMIN_EMAIL_VAL} (via Continue with Google)"
echo "  Java Runtime     : $(command -v java || echo 'installed in /usr/lib/jvm')"
echo ""
echo "  IMPORTANT — GOOGLE SIGN-IN ON CUSTOM VPS IP / DOMAIN:"
echo "    localhost & 127.0.0.1 work immediately. Agar aap VPS IP ya"
echo "    custom domain par Sign in with Google use karte hain, toh Firebase"
echo "    Console -> Authentication -> Settings -> Authorized Domains me"
echo "    apna domain/IP (${DOMAIN_NAME:-${PANEL_IP}}) zaroor add karein!"
echo ""
echo "  QUICK MANAGEMENT COMMANDS:"
echo "    skyyy-node status    -> Check service status"
echo "    skyyy-node logs      -> Live panel & Minecraft server logs"
echo "    skyyy-node restart   -> Restart panel"
echo "    skyyy-node update    -> Pull latest code from GitHub & rebuild"
echo "======================================================================"
