#!/usr/bin/env bash
# ===========================================================================
# install-bench.sh  —  v16 bench install for a 1 OCPU / 6 GB Ampere (ARM64)
# Ubuntu 24.04 box. MariaDB backend. Python 3.14 via uv, Node 24 via NodeSource.
#
# Apps on the bench (all version-16): frappe, erpnext, healthcare(marley), webshop.
# Each SITE later installs only the apps it needs (clinics vs the store).
#
# Run as the default 'ubuntu' user (passwordless sudo). Never run bench as root.
#   export MYSQL_ROOT_PASSWORD='...'
#   chmod +x install-bench.sh && ./install-bench.sh
# ===========================================================================
set -euo pipefail

FRAPPE_BRANCH="version-16"
NODE_MAJOR="24"                 # v16 requires Node >= 24
PY_VERSION="3.14"               # v16 requires Python >=3.14,<3.15
BENCH_DIR="$HOME/frappe-bench"
WKHTML_VER="0.12.6.1-3"
# Webshop's version-16 branch is missing exactly one erpnext-v16 compat fix
# ("fix: bad import caused due to erpnext refactor", #362) that only landed on
# develop. Cherry-picked after get-app below.
WEBSHOP_FIX_SHA="1a5239d4482800b8fe1cb7d88c4ea0d9e837a03e"
MYSQL_ROOT_PASSWORD="${MYSQL_ROOT_PASSWORD:-}"

log() { echo -e "\n\033[1;32m==> $*\033[0m"; }
[[ -z "$MYSQL_ROOT_PASSWORD" ]] && { echo "Set MYSQL_ROOT_PASSWORD first." >&2; exit 1; }

# ----- 1. Base packages -----
log "Base packages"
sudo apt-get update
sudo apt-get install -y \
  git build-essential python3-dev python3-venv python3-pip pipx \
  redis-server mariadb-server mariadb-client libmariadb-dev \
  xvfb libfontconfig fontconfig libxrender1 cron nginx supervisor \
  curl wget

# ----- 2. Python 3.14 via uv (no distro ships 3.14 in stable repos yet) -----
if ! command -v uv >/dev/null; then
  log "Installing uv"
  curl -LsSf https://astral.sh/uv/install.sh | sh
fi
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
log "Installing Python ${PY_VERSION} via uv"
uv python install "${PY_VERSION}"
PY_BIN="$(uv python find ${PY_VERSION})"
echo "Python: $PY_BIN ($($PY_BIN --version))"

# ----- 3. Node 24 + Yarn (ARM64-native via NodeSource) -----
if ! command -v node >/dev/null || [[ "$(node -v | cut -d. -f1 | tr -d v)" -lt "$NODE_MAJOR" ]]; then
  log "Installing Node ${NODE_MAJOR}"
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | sudo -E bash -
  sudo apt-get install -y nodejs
fi
sudo corepack enable 2>/dev/null || sudo npm install -g yarn

# ----- 4. wkhtmltopdf (patched qt, arm64) -----
# The wkhtmltopdf packaging repo is archived; there is no noble build, but the
# jammy deb installs on 24.04 (libssl3t64 Provides: libssl3). v16 can also use
# a Chrome-based PDF generator; install `chromium` and set pdf_generator=chrome
# if you prefer that path.
if ! wkhtmltopdf --version 2>/dev/null | grep -q "with patched qt"; then
  log "Installing patched wkhtmltopdf (arm64)"
  DEB="wkhtmltox_${WKHTML_VER}.jammy_arm64.deb"
  wget -q "https://github.com/wkhtmltopdf/packaging/releases/download/${WKHTML_VER}/${DEB}"
  sudo apt-get install -y "./${DEB}"; rm -f "${DEB}"
fi

# ----- 5. MariaDB config (utf8mb4 + low-RAM tuning) -----
log "Configuring MariaDB"
sudo tee /etc/mysql/mariadb.conf.d/frappe.cnf >/dev/null <<'CNF'
[mysqld]
character-set-client-handshake = FALSE
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
innodb-buffer-pool-size = 512M
innodb-file-per-table = 1
max_connections = 60
[mysql]
default-character-set = utf8mb4
CNF
sudo systemctl restart mariadb
log "Setting MariaDB root password"
sudo mysql <<SQL || true
ALTER USER 'root'@'localhost' IDENTIFIED BY '${MYSQL_ROOT_PASSWORD}';
DELETE FROM mysql.user WHERE User='';
DROP DATABASE IF EXISTS test;
FLUSH PRIVILEGES;
SQL

# ----- 6. bench CLI -----
log "Installing frappe-bench"
pipx install frappe-bench || pipx upgrade frappe-bench || true
pipx ensurepath

# ----- 7. Init bench on version-16 with the uv Python 3.14 -----
if [[ ! -d "$BENCH_DIR" ]]; then
  log "Initialising bench (${FRAPPE_BRANCH}, Python ${PY_VERSION})"
  bench init --frappe-branch "$FRAPPE_BRANCH" --python "$PY_BIN" "$BENCH_DIR"
fi
cd "$BENCH_DIR"

# ----- 8. Fetch apps (all pinned to version-16) -----
get_app() { # name repo
  [[ -d "apps/$1" ]] || { log "Getting $1 @ ${FRAPPE_BRANCH}"; bench get-app --branch "$FRAPPE_BRANCH" "$1" "$2"; }
}
get_app erpnext    https://github.com/frappe/erpnext
get_app healthcare https://github.com/earthians/marley     # clinics
get_app payments   https://github.com/frappe/payments      # required by webshop
get_app webshop    https://github.com/frappe/webshop       # getkaithari.com store

# ----- 8b. Webshop erpnext-v16 compat fix (missing from version-16) -----
if ! git -C apps/webshop log --grep 'bad import caused due to erpnext refactor' --oneline | grep -q .; then
  log "Applying webshop compat fix (cherry-pick ${WEBSHOP_FIX_SHA:0:7})"
  # bench get-app names the remote 'upstream', not 'origin' — detect it
  WEBSHOP_REMOTE="$(git -C apps/webshop remote | head -1)"
  git -C apps/webshop fetch --depth 10 "${WEBSHOP_REMOTE}" develop
  git -C apps/webshop -c user.name=bench -c user.email=bench@localhost \
    cherry-pick "${WEBSHOP_FIX_SHA}"
fi

log "Bench ready:"; bench version || ls apps

cat <<'NEXT'
------------------------------------------------------------------
Next:
  1) Create the clothing store:
       ./scripts/new-store.sh getkaithari.com
  2) Create clinic tenants:
       ./scripts/new-clinic.sh clinica.example.com
  3) Go production (supervisor + nginx + worker tuning + dns_multitenant):
       ./scripts/setup-production.sh
  4) TLS per domain (after DNS points here; install certbot first —
     bench does NOT install it; issuance briefly stops nginx for all sites):
       sudo snap install certbot --classic
       sudo env PATH=$PATH bench setup lets-encrypt <domain>
------------------------------------------------------------------
NEXT
