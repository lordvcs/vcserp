# ===========================================================================
# Makefile — local Frappe v16 dev on PikaOS 4 (Debian-based) or any Debian/Ubuntu.
#
# Stack mirrors production: version-16 + erpnext + healthcare(marley) + webshop,
# on MariaDB (SQLite is NOT usable — ERPNext isn't supported on it), with
# Python 3.14 via uv and Node 24. Dev runs in developer mode via `bench start`.
#
# First run:
#     make prereqs      # uv+Python3.14, Node24, MariaDB, redis, wkhtmltopdf
#     make db-pass      # set MariaDB root password to match DB_ROOT_PASS
#     make bench        # bench CLI + init version-16 bench (Python 3.14)
#     make apps         # erpnext + healthcare(marley) + webshop (+compat fix)
#     make clinic       # physio.localhost  (erpnext + healthcare)
#     make store        # store.localhost   (erpnext + webshop)   [optional]
#     make start        # http://physio.localhost:8000
# ===========================================================================

FRAPPE_BRANCH ?= version-16
PY_VERSION    ?= 3.14
NODE_MAJOR    ?= 24
# Bench lives inside the project root (gitignored) to keep $HOME clean
BENCH_DIR     ?= $(CURDIR)/frappe-bench
CLINIC_SITE   ?= physio.localhost
STORE_SITE    ?= store.localhost
ADMIN_PASS    ?= admin
DB_ROOT_PASS  ?= root
# wkhtmltopdf deb codename: bookworm for Debian-based (PikaOS 4), jammy for Ubuntu
WKHTML_CODENAME ?= bookworm
# webshop version-16 is missing one erpnext-v16 compat fix (develop-only, #362)
WEBSHOP_FIX_SHA ?= 1a5239d4482800b8fe1cb7d88c4ea0d9e837a03e
BIN            = export PATH="$(HOME)/.local/bin:$(HOME)/.cargo/bin:$$PATH";

.PHONY: help prereqs uv-python node wkhtmltopdf mariadb db-pass bench apps \
        clinic store app start migrate build backup branches drop-clinic clean

help:
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
	  awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

prereqs: uv-python node wkhtmltopdf mariadb ## Install all system dependencies
	sudo apt-get update
	sudo apt-get install -y git build-essential python3-dev python3-venv \
	  python3-pip pipx redis-server libmariadb-dev xvfb libfontconfig \
	  fontconfig libxrender1 curl wget
	pipx ensurepath

uv-python: ## Install uv + Python $(PY_VERSION) (no distro ships 3.14 in stable repos)
	@command -v uv >/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh
	$(BIN) uv python install $(PY_VERSION)
	$(BIN) echo "Python: $$(uv python find $(PY_VERSION))"

node: ## Install Node $(NODE_MAJOR) + yarn (NodeSource)
	@if ! command -v node >/dev/null || [ "$$(node -v | cut -d. -f1 | tr -d v)" -lt "$(NODE_MAJOR)" ]; then \
	  curl -fsSL https://deb.nodesource.com/setup_$(NODE_MAJOR).x | sudo -E bash - ; \
	  sudo apt-get install -y nodejs ; \
	fi
	@command -v yarn >/dev/null || corepack enable --install-directory $(HOME)/.local/bin 2>/dev/null || \
	  sudo corepack enable 2>/dev/null || npm install -g yarn

wkhtmltopdf: ## Install patched-qt wkhtmltopdf ($(WKHTML_CODENAME), arch auto-detected)
	@if ! wkhtmltopdf --version 2>/dev/null | grep -q "with patched qt"; then \
	  ARCH=$$(dpkg --print-architecture); \
	  DEB=wkhtmltox_0.12.6.1-3.$(WKHTML_CODENAME)_$${ARCH}.deb; \
	  wget -q https://github.com/wkhtmltopdf/packaging/releases/download/0.12.6.1-3/$${DEB}; \
	  sudo apt-get install -y ./$${DEB}; rm -f $${DEB}; \
	fi

mariadb: ## Install + configure MariaDB (utf8mb4)
	sudo apt-get install -y mariadb-server mariadb-client
	printf '[mysqld]\ncharacter-set-client-handshake = FALSE\ncharacter-set-server = utf8mb4\ncollation-server = utf8mb4_unicode_ci\ninnodb-file-per-table = 1\n[mysql]\ndefault-character-set = utf8mb4\n' | sudo tee /etc/mysql/mariadb.conf.d/frappe.cnf >/dev/null
	sudo systemctl restart mariadb

db-pass: ## Set MariaDB root password to DB_ROOT_PASS
	sudo mysql -e "ALTER USER 'root'@'localhost' IDENTIFIED BY '$(DB_ROOT_PASS)'; FLUSH PRIVILEGES;"

bench: ## Install bench CLI + init the version-16 bench on Python $(PY_VERSION)
	pipx install frappe-bench || pipx upgrade frappe-bench || true
	$(BIN) test -d $(BENCH_DIR) || bench init --frappe-branch $(FRAPPE_BRANCH) \
	  --no-backups --python "$$(uv python find $(PY_VERSION))" $(BENCH_DIR)
	# --no-backups: skips crontab registration (PikaOS has no cron; dev doesn't need it)

apps: ## Fetch erpnext + healthcare(marley) + payments + webshop (+ compat fix)
	$(BIN) cd $(BENCH_DIR) && \
	  ( [ -d apps/erpnext ]    || bench get-app --branch $(FRAPPE_BRANCH) erpnext    https://github.com/frappe/erpnext ) && \
	  ( [ -d apps/healthcare ] || bench get-app --branch $(FRAPPE_BRANCH) healthcare https://github.com/earthians/marley ) && \
	  ( [ -d apps/payments ]   || bench get-app --branch $(FRAPPE_BRANCH) payments   https://github.com/frappe/payments ) && \
	  ( [ -d apps/webshop ]    || bench get-app --branch $(FRAPPE_BRANCH) webshop    https://github.com/frappe/webshop ) && \
	  ( git -C apps/webshop log --grep 'bad import caused due to erpnext refactor' --oneline | grep -q . || \
	    ( git -C apps/webshop fetch --depth 10 "$$(git -C apps/webshop remote | head -1)" develop && \
	      git -C apps/webshop -c user.name=bench -c user.email=bench@localhost cherry-pick $(WEBSHOP_FIX_SHA) ) )

clinic: ## Create $(CLINIC_SITE) with erpnext + healthcare (+ physio_suite if present)
	$(BIN) cd $(BENCH_DIR) && \
	  bench new-site $(CLINIC_SITE) --admin-password $(ADMIN_PASS) \
	    --mariadb-root-password $(DB_ROOT_PASS) --mariadb-user-host-login-scope='%' && \
	  bench --site $(CLINIC_SITE) install-app erpnext && \
	  bench --site $(CLINIC_SITE) install-app healthcare && \
	  ( [ -d apps/physio_suite ] && bench --site $(CLINIC_SITE) install-app physio_suite || true ) && \
	  bench --site $(CLINIC_SITE) set-config developer_mode 1
	@echo ">> add to /etc/hosts:  127.0.0.1  $(CLINIC_SITE)"

store: ## Create $(STORE_SITE) with erpnext + webshop (the getkaithari-style store)
	$(BIN) cd $(BENCH_DIR) && \
	  bench new-site $(STORE_SITE) --admin-password $(ADMIN_PASS) \
	    --mariadb-root-password $(DB_ROOT_PASS) --mariadb-user-host-login-scope='%' && \
	  bench --site $(STORE_SITE) install-app erpnext && \
	  bench --site $(STORE_SITE) install-app payments && \
	  bench --site $(STORE_SITE) install-app webshop && \
	  bench --site $(STORE_SITE) set-config developer_mode 1
	@echo ">> add to /etc/hosts:  127.0.0.1  $(STORE_SITE)"

app: ## Scaffold your physio_suite custom app on the bench
	$(BIN) cd $(BENCH_DIR) && bench new-app physio_suite

start: ## Run the dev server (bench start)
	$(BIN) cd $(BENCH_DIR) && bench start

migrate: ## Migrate $(CLINIC_SITE)
	$(BIN) cd $(BENCH_DIR) && bench --site $(CLINIC_SITE) migrate

build: ## Rebuild JS/CSS assets
	$(BIN) cd $(BENCH_DIR) && bench build

backup: ## Local backup of $(CLINIC_SITE) with files
	$(BIN) cd $(BENCH_DIR) && bench --site $(CLINIC_SITE) backup --with-files

branches: ## Show version branches available on each app repo
	@for r in frappe/frappe frappe/erpnext earthians/marley frappe/webshop; do \
	  printf "%-22s " $$r; git ls-remote --heads https://github.com/$$r 'version-*' | grep -oE 'version-[0-9]+' | sort -uV | tr '\n' ' '; echo; done

drop-clinic: ## Delete $(CLINIC_SITE) (destructive)
	$(BIN) cd $(BENCH_DIR) && bench drop-site $(CLINIC_SITE) --mariadb-root-password $(DB_ROOT_PASS) --force

clean: ## Remove the whole bench (destructive!)
	rm -rf $(BENCH_DIR)
