#!/usr/bin/env bash
#
# One-shot ActiScore installer for a fresh Ubuntu 22.04/24.04 VPS.
#
#   sudo bash backend/deploy/install.sh api.acticosinfotech.com
#
# Installs Node 22, Caddy (automatic HTTPS), MediaMTX (RTMP + HLS), copies this
# repo to /opt/crikapp, creates a service user and starts everything.
# Re-running is safe: it updates code/config and keeps backend/.env untouched.

set -euo pipefail

DOMAIN="${1:-api.acticosinfotech.com}"
APP_DIR="/opt/crikapp"
SERVICE_USER="crikapp"
SSH_PORT="${SSH_PORT:-22}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root:  sudo bash $0 $DOMAIN" >&2
  exit 1
fi

echo "==> ActiScore install"
echo "    domain : $DOMAIN"
echo "    code   : $APP_DIR"
echo "    source : $REPO_ROOT"

export DEBIAN_FRONTEND=noninteractive

# ---------------------------------------------------------------- base packages
apt-get update -y
apt-get install -y --no-install-recommends \
  curl ca-certificates gnupg rsync ufw openssl

# ---------------------------------------------------------------------- Node 22
need_node=1
if command -v node >/dev/null 2>&1; then
  major="$(node -p 'process.versions.node.split(".")[0]')"
  [ "$major" -ge 22 ] && need_node=0
fi
if [ "$need_node" -eq 1 ]; then
  echo "==> Installing Node.js 22"
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi

# ------------------------------------------------------------------------ Caddy
if ! command -v caddy >/dev/null 2>&1; then
  echo "==> Installing Caddy"
  apt-get install -y --no-install-recommends debian-keyring debian-archive-keyring apt-transport-https
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' \
    | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' \
    > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -y
  apt-get install -y caddy
fi

# ---------------------------------------------------------------------- MediaMTX
if ! command -v mediamtx >/dev/null 2>&1; then
  echo "==> Installing MediaMTX"
  case "$(dpkg --print-architecture)" in
    amd64) MTX_ARCH="amd64" ;;
    arm64) MTX_ARCH="arm64" ;;
    *) echo "Unsupported CPU architecture: $(dpkg --print-architecture)" >&2; exit 1 ;;
  esac
  MTX_TAG="$(curl -fsSL https://api.github.com/repos/bluenviron/mediamtx/releases/latest \
    | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1)"
  if [ -z "$MTX_TAG" ]; then
    echo "Could not resolve the latest MediaMTX release." >&2
    exit 1
  fi
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/mediamtx.tar.gz" \
    "https://github.com/bluenviron/mediamtx/releases/download/${MTX_TAG}/mediamtx_${MTX_TAG}_linux_${MTX_ARCH}.tar.gz"
  tar -xzf "$tmp/mediamtx.tar.gz" -C "$tmp"
  install -m 0755 "$tmp/mediamtx" /usr/local/bin/mediamtx
  rm -rf "$tmp"
  echo "    MediaMTX $MTX_TAG"
fi

# ------------------------------------------------------------------- service user
if ! id -u "$SERVICE_USER" >/dev/null 2>&1; then
  echo "==> Creating service user $SERVICE_USER"
  useradd --system --create-home --shell /usr/sbin/nologin "$SERVICE_USER"
fi

# ----------------------------------------------------------------------- code
mkdir -p "$APP_DIR"
if [ "$REPO_ROOT" != "$APP_DIR" ]; then
  echo "==> Copying code to $APP_DIR"
  rsync -a --delete \
    --exclude='.git' \
    --exclude='node_modules' \
    --exclude='backend/.env' \
    --exclude='backend/bin' \
    --exclude='sports/build' \
    --exclude='sports/.dart_tool' \
    "$REPO_ROOT"/ "$APP_DIR"/
fi

echo "==> Installing backend dependencies"
(cd "$APP_DIR/backend" && npm ci --omit=dev)

if [ -f "$APP_DIR/admin/package.json" ] && [ ! -d "$APP_DIR/admin/dist" ]; then
  echo "==> Building admin panel"
  (cd "$APP_DIR/admin" && npm ci && npm run build)
fi

# ------------------------------------------------------------------- environment
ENV_FILE="$APP_DIR/backend/.env"
if [ ! -f "$ENV_FILE" ]; then
  echo "==> Creating $ENV_FILE"
  JWT_SECRET="$(openssl rand -hex 32)"
  ADMIN_KEY="$(openssl rand -hex 12)"
  cat > "$ENV_FILE" <<EOF
# Neon Postgres — Dashboard -> Connect -> copy the pooled connection string.
DATABASE_URL=postgresql://user:password@host/db?sslmode=require

PORT=5000
JWT_SECRET=$JWT_SECRET
ADMIN_KEY=$ADMIN_KEY

# MediaMTX is a separate systemd service on this VPS.
STREAMING=0
EOF
  echo "    ADMIN_KEY=$ADMIN_KEY  (save this for /admin)"
fi

# ------------------------------------------------------------------- services
echo "==> Installing MediaMTX config and systemd units"
install -m 0644 "$APP_DIR/backend/deploy/mediamtx.yml" /etc/crikapp-mediamtx.yml
install -m 0644 "$APP_DIR/backend/deploy/crikapp-mediamtx.service" /etc/systemd/system/crikapp-mediamtx.service
install -m 0644 "$APP_DIR/backend/deploy/crikapp-backend.service" /etc/systemd/system/crikapp-backend.service

echo "==> Writing Caddyfile for $DOMAIN"
sed "s/api\.acticosinfotech\.com/${DOMAIN}/g" "$APP_DIR/backend/deploy/Caddyfile" \
  > /etc/caddy/Caddyfile

chown -R "$SERVICE_USER:$SERVICE_USER" "$APP_DIR"
chmod 600 "$ENV_FILE"

# --------------------------------------------------------------------- firewall
echo "==> Configuring ufw (SSH $SSH_PORT, HTTP, HTTPS, RTMP, WebRTC)"
ufw allow "$SSH_PORT/tcp" >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw allow 1935/tcp >/dev/null
ufw allow 8889/tcp >/dev/null
ufw allow 8189/udp >/dev/null
ufw --force enable >/dev/null

# ----------------------------------------------------------------------- start
echo "==> Starting services"
systemctl daemon-reload

systemctl enable --now crikapp-mediamtx
systemctl enable caddy
caddy validate --config /etc/caddy/Caddyfile >/dev/null
systemctl restart caddy

if grep -Eq '^DATABASE_URL=postgres(ql)?://' "$ENV_FILE" \
   && ! grep -q 'user:password@host' "$ENV_FILE"; then
  systemctl enable --now crikapp-backend
else
  echo
  echo "!! DATABASE_URL is still the placeholder — backend NOT started."
  echo "!! Edit $ENV_FILE, then run:"
  echo "!!   systemctl enable --now crikapp-backend"
fi

cat <<EOF

==============================================================
 ActiScore is installed.
==============================================================
 API      https://$DOMAIN/api/health
 Admin    https://$DOMAIN/admin
 Overlay  https://$DOMAIN/overlay/
 HLS      https://$DOMAIN/live/<key>/index.m3u8
 RTMP     rtmp://$DOMAIN:1935/live
 WebRTC   http://$DOMAIN:8889/live/<key>   (WHIP/WHEP)

 OBS: Service "Custom"
      Server  rtmp://$DOMAIN:1935/live
      Key     cricket

 Logs:
   journalctl -u crikapp-backend -f
   journalctl -u crikapp-mediamtx -f
   journalctl -u caddy -f

 DNS: point an A record for $DOMAIN at this server.
      If the zone is on Cloudflare, set that record to
      DNS-only (grey cloud) — the orange proxy cannot
      carry RTMP on port 1935.
==============================================================
EOF
