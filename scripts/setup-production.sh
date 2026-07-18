#!/usr/bin/env bash
# ===========================================================================
# setup-production.sh  —  supervisor + nginx, with worker counts trimmed for
# a single core / 6 GB. Run after at least one site exists.
# ===========================================================================
set -euo pipefail
BENCH_DIR="$HOME/frappe-bench"; cd "$BENCH_DIR"
export PATH="$HOME/.local/bin:$PATH"
USER_NAME="$(whoami)"

echo "==> Enabling DNS multitenancy (required later by 'bench setup lets-encrypt')"
bench config dns_multitenant on

echo "==> Enabling production (supervisor + nginx)"
sudo env "PATH=$PATH" bench setup production "$USER_NAME" --yes

echo "==> Forcing gunicorn to 2 workers (single-core friendly)"
sed -i -E 's/(gunicorn[^\n]*-w )[0-9]+/\12/' config/supervisor.conf || true

sudo supervisorctl reread
sudo supervisorctl update
sudo systemctl reload nginx

echo "==> Verify:"
grep -o 'gunicorn.*-w [0-9]*' config/supervisor.conf | head -1
cat <<'TLS'
    TLS per domain once DNS resolves here:
      1) install certbot first (bench does NOT install it):
           sudo snap install certbot --classic   # or: sudo apt-get install -y certbot
      2) per domain (issuance briefly STOPS nginx for all sites — run off-hours):
           sudo env PATH=$PATH bench setup lets-encrypt <domain>
TLS
