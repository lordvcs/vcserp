#!/usr/bin/env bash
# ===========================================================================
# new-clinic.sh  —  Create one physiotherapy clinic tenant.
#   ./new-clinic.sh clinica.example.com
# Installs erpnext + healthcare(marley) (+ physio_suite if present on the bench).
# Each clinic = its own database (isolated from other clinics and the store).
# ===========================================================================
set -euo pipefail
BENCH_DIR="$HOME/frappe-bench"
SITE="${1:-}"
[[ -z "$SITE" ]] && { echo "Usage: $0 <clinic-domain>" >&2; exit 1; }
: "${MYSQL_ROOT_PASSWORD:?Set MYSQL_ROOT_PASSWORD}"
: "${FRAPPE_ADMIN_PASSWORD:?Set FRAPPE_ADMIN_PASSWORD}"
cd "$BENCH_DIR"; export PATH="$HOME/.local/bin:$PATH"

echo "==> Creating clinic site $SITE"
# --mariadb-user-host-login-scope replaces the deprecated --no-mariadb-socket
bench new-site "$SITE" \
  --db-name "$(echo "$SITE" | tr '.-' '__')" \
  --mariadb-root-password "$MYSQL_ROOT_PASSWORD" \
  --admin-password "$FRAPPE_ADMIN_PASSWORD" \
  --mariadb-user-host-login-scope='%'

echo "==> Installing ERPNext + Healthcare (Marley)"
bench --site "$SITE" install-app erpnext
bench --site "$SITE" install-app healthcare
# Your physio customizations, if the app is on the bench:
[[ -d apps/physio_suite ]] && bench --site "$SITE" install-app physio_suite || true

bench setup add-domain "$SITE" --site "$SITE" || true
bench --site "$SITE" set-config developer_mode 0
bench --site "$SITE" enable-scheduler

cat <<DONE
==> Clinic site ready: $SITE
    LANDING PAGE + BOOKING come from physio_suite:
      - Fill in 'Clinic Settings' in Desk (contact, address, hours, map)
      - Set each Healthcare Practitioner's availability schedule and tick
        'Show in Online Booking'
      - Public booking page: https://$SITE/book
    Healthcare Settings: enable email appointment alerts (+ auto-invoice if wanted)
    Then point DNS (A record) at this box and (after 'bench config dns_multitenant on'
    and installing certbot):
      sudo env PATH=\$PATH bench setup lets-encrypt $SITE
    NOTE: cert issuance briefly stops nginx for ALL sites on the bench.
DONE
