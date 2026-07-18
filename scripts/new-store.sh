#!/usr/bin/env bash
# ===========================================================================
# new-store.sh  —  Create the e-commerce store tenant (erpnext + webshop).
#   ./new-store.sh getkaithari.com
# Own database, own domain; shares the bench with the clinic sites.
# ===========================================================================
set -euo pipefail
BENCH_DIR="$HOME/frappe-bench"
SITE="${1:-}"
[[ -z "$SITE" ]] && { echo "Usage: $0 <store-domain>" >&2; exit 1; }
: "${MYSQL_ROOT_PASSWORD:?Set MYSQL_ROOT_PASSWORD}"
: "${FRAPPE_ADMIN_PASSWORD:?Set FRAPPE_ADMIN_PASSWORD}"
cd "$BENCH_DIR"; export PATH="$HOME/.local/bin:$PATH"

echo "==> Creating store site $SITE"
# --mariadb-user-host-login-scope replaces the deprecated --no-mariadb-socket
bench new-site "$SITE" \
  --db-name "$(echo "$SITE" | tr '.-' '__')" \
  --mariadb-root-password "$MYSQL_ROOT_PASSWORD" \
  --admin-password "$FRAPPE_ADMIN_PASSWORD" \
  --mariadb-user-host-login-scope='%'

echo "==> Installing ERPNext + Payments + Webshop"
bench --site "$SITE" install-app erpnext
bench --site "$SITE" install-app payments   # webshop hard-requires it
bench --site "$SITE" install-app webshop

bench setup add-domain "$SITE" --site "$SITE" || true
bench --site "$SITE" set-config developer_mode 0
bench --site "$SITE" enable-scheduler

cat <<DONE
==> Store site ready: $SITE
    Configure it in Desk:
      - Create Items (your clothing catalogue) + Item Prices
      - Mark items as 'Website Item' to publish them to the shop
      - E Commerce Settings: enable Shopping Cart, checkout, wishlist, reviews
      - Add a Payment Gateway (Razorpay for India / Stripe)
    Storefront lives at:  https://$SITE/all-products
    Then point DNS (A record) at this box and (after 'bench config dns_multitenant on'
    and installing certbot):
      sudo env PATH=\$PATH bench setup lets-encrypt $SITE
    NOTE: cert issuance briefly stops nginx for ALL sites on the bench.
DONE
