# Physiotherapy Clinics + E-commerce on Frappe v16 (single bench)

One Frappe **v16** bench, multi-tenant, serving both **physiotherapy clinic**
sites and a **clothing e-commerce store** (`getkaithari.com`), sized for a
**1 OCPU / 6 GB Ampere (ARM64)** OCI free-tier box. Terraform provisions the
server; a Makefile runs an identical local dev stack on **PikaOS 4**.

## Decisions baked in
- **Everything on `version-16`** — frappe, erpnext, healthcare (Marley), payments, webshop (all confirmed to have a version-16 branch). `payments` is a hard dependency of webshop (`required_apps`), discovered at install time — always fetch it before webshop.
- **Webshop compat fix**: webshop's `version-16` is 1 commit behind `develop`, and that commit (`1a5239d`, "fix: bad import caused due to erpnext refactor") is required against current erpnext v16 — `make apps` / `install-bench.sh` cherry-pick it automatically.
- **MariaDB on both dev and production.** SQLite is *not* usable here: ERPNext relies on MariaDB-specific SQL, and SQLite's single-writer model can't handle Frappe's multi-worker production processes. Frappe's floor is MariaDB 10.6+, so Ubuntu 24.04's default 10.11 is fine (the `uca1400` collation-default change only affects MariaDB 11.5+, and Frappe pins `utf8mb4_unicode_ci` explicitly anyway).
- **Python 3.14 + Node 24 via `uv`/NodeSource.** v16 requires `>=3.14,<3.15` (pyproject.toml) and Node `>=24` (package.json engines). No distro ships Python 3.14 in stable repos yet, so `uv` installs it on both dev and server.
- **One bench, many isolated sites** (per-tenant databases).
- **`--mariadb-user-host-login-scope='%'`** on `bench new-site` — the old `--no-mariadb-socket` flag is deprecated in the v16 code (official docs lag).

## Architecture

```
OCI Ampere A1.Flex  (1 OCPU / 6 GB, Ubuntu 24.04 arm64, 4 GB swap, MariaDB)
└── one bench (version-16):  frappe · erpnext · healthcare(marley) · payments · webshop · physio_suite
    ├── getkaithari.com     → erpnext + payments + webshop     (clothing store)
    ├── clinica.example.com → erpnext + healthcare + physio_suite
    └── clinicb.example.com → erpnext + healthcare + physio_suite
```

Shared code, isolated data. Nightly `bench --site all backup` keeps **5 rolling
daily sets locally** and **~30 days of history client-side-encrypted on Google
Drive** (`rclone copy` + independent age-based cloud pruning — local mistakes
can never delete cloud history).

## Layout
```
.                              ← project root (this repo)
├── README.md                  ← this file
├── Makefile                   ← LOCAL dev on PikaOS 4 (v16, MariaDB, uv 3.14, Node 24)
├── terraform/                 ← provision the OCI ARM box (Ubuntu 24.04)
│   ├── provider.tf variables.tf network.tf compute.tf outputs.tf
│   ├── cloud-init.yaml         ← swap + host firewall + base packages
│   └── terraform.tfvars.example
├── scripts/                   ← run on the SERVER
│   ├── install-bench.sh        ← uv Python 3.14, Node 24, MariaDB, bench + apps (v16)
│   ├── new-store.sh            ← create getkaithari.com (erpnext + webshop)
│   ├── new-clinic.sh           ← create a clinic tenant (erpnext + healthcare + physio_suite)
│   ├── setup-production.sh     ← supervisor/nginx + dns_multitenant + worker tuning
│   ├── backup.sh               ← encrypted backup: 5 local sets, ~30 days on Google Drive
│   └── rclone-setup.md         ← headless Google Drive crypt setup
├── systemd/
│   ├── frappe-backup.service
│   └── frappe-backup.timer     ← daily (24 h cadence)
└── frappeerpplan/             ← temporary planning assets (gitignored, not part of the project)
```
The local dev bench is created at **`./frappe-bench/`** inside the project root
(gitignored — it's huge and machine-specific; override with `BENCH_DIR=...`).
The custom **`physio_suite`** app is scaffolded into it (`make app` →
`./frappe-bench/apps/physio_suite`) as its own git repo — it is not tracked here.

## Prerequisites
- OCI account (Ampere capacity easier on Pay-As-You-Go; regions: Mumbai, Hyderabad, Singapore, Frankfurt).
- OCI API key → tenancy/user OCIDs, fingerprint, private key, region.
- Domains you control (`getkaithari.com`, plus a subdomain per clinic).
- Local: `terraform`, `git`, an SSH keypair. A Google account for backups.

## Part A — Local dev on PikaOS 4
```bash
make prereqs          # uv+Python 3.14, Node 24, MariaDB, redis, wkhtmltopdf(bookworm)
make db-pass          # set MariaDB root password (DB_ROOT_PASS, default 'root')
make bench            # bench CLI + init version-16 bench on Python 3.14
make apps             # erpnext + healthcare(marley) + webshop (+ compat cherry-pick)
make app              # scaffold your physio_suite custom app
make clinic           # physio.localhost   (erpnext + healthcare + physio_suite)
make store            # store.localhost    (erpnext + webshop)   [optional locally]
echo "127.0.0.1 physio.localhost store.localhost" | sudo tee -a /etc/hosts
make start            # → http://physio.localhost:8000   (Administrator / admin)
```
`make branches` re-checks app version branches. `make help` lists targets.
> The Makefile installs the **bookworm** wkhtmltopdf deb (PikaOS is
> Debian-based); the server script uses the jammy build. If Node in apt is
> < 24, the `node` target installs 24 from NodeSource.

## Part B — Provision the server
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # fill OCIDs, region, keys
terraform init && terraform apply              # prints public_ip + ssh_command
```
Creates the A1.Flex (1 OCPU/6 GB) on Ubuntu 24.04 arm64; cloud-init adds 4 GB
swap, kernel tuning, and opens 80/443 in the host firewall (OCI gotcha).

## Part C — Install the stack
```bash
scp -r "$(pwd)" ubuntu@<public_ip>:~/frappe-deploy
ssh ubuntu@<public_ip> 'cd frappe-deploy && chmod +x scripts/*.sh && \
  MYSQL_ROOT_PASSWORD=<strong> ./scripts/install-bench.sh'
```
(The systemd backup unit expects the repo at `/home/ubuntu/frappe-deploy` —
keep that path.)

## Part D — Create the store and the clinics
```bash
export MYSQL_ROOT_PASSWORD=<strong>; export FRAPPE_ADMIN_PASSWORD=<strong>
./scripts/new-store.sh  getkaithari.com
./scripts/new-clinic.sh clinica.example.com
./scripts/new-clinic.sh clinicb.example.com
```
Point each domain's DNS A-record at the box.
- **Store**: publish Items as Website Items; E-Commerce Settings → enable cart/checkout/wishlist; add a payment gateway. Storefront at `/all-products`.
- **Clinic**: fill in **Clinic Settings** (physio_suite) for the landing page (contact, address, hours, map); set Healthcare Practitioner availability + tick *Show in Online Booking*; public booking lives at `/book` (creates Healthcare **Patient Appointments** with double-booking protection).

## Part E — Production + TLS
```bash
./scripts/setup-production.sh          # supervisor+nginx, dns_multitenant on, 2 gunicorn workers
sudo snap install certbot --classic    # bench does NOT install certbot itself
sudo env PATH=$PATH bench setup lets-encrypt getkaithari.com
sudo env PATH=$PATH bench setup lets-encrypt clinica.example.com
```
Notes (verified from bench source): `lets-encrypt` silently no-ops without
`dns_multitenant` (setup-production.sh enables it); it issues **one cert per
domain**; and **nginx stops during each issuance — every site on the bench goes
briefly offline**, so run it off-hours.

## Part F — Backups (5 local sets + ~30 days encrypted in the cloud)
Configure rclone once (`scripts/rclone-setup.md`: a `gdrive` drive remote + a
`gdrive-crypt` crypt remote). Then:
```bash
sudo cp systemd/frappe-backup.* /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now frappe-backup.timer
sudo systemctl start frappe-backup.service    # test run
```
`backup.sh` backs up every site with files, pushes to Google Drive **first**
(`rclone copy` — cloud history is independent of local pruning), keeps the
**5 newest sets locally**, and age-prunes the cloud copy at ~30 days
(`--drive-use-trash=false`, since trashed files still count against quota).
Restore: pull a set from `gdrive-crypt:` and `bench --site <site> restore <dump>.sql.gz`.

## Living within 1 OCPU / 6 GB
Tuned already: 4 GB swap, `swappiness=10`, MariaDB 512 MB buffer pool, gunicorn
2 workers. Rules: build assets off-hours (or on your dev box) since `bench build`
/ `bench update` spike CPU+RAM; don't schedule reminder blasts and reports at the
same minute; watch `free -h` / `htop`. Capacity: plan ~2–4 lightly-used clinics
plus a low-traffic store on 1/6; move to a paid instance before pushing past that.

## Upgrades & maintenance
Back up first, then `bench update` (stays within version-16). All tenants share
the bench, so updates hit everyone at once — rehearse on your PikaOS dev box.
Webshop is the most fragile app (~1 commit per 4 months; needs the cherry-pick) —
validate the store specifically after every update. v16 major jumps change
Python/Node runtimes; do those on staging, never in place.

## Security & compliance
Lock `allowed_ssh_cidr` to your IP (or use Tailscale/WireGuard). TLS on every
site. The free tier is for piloting — move real patient/customer data to a paid,
backed-up instance and put proper data-processing agreements in place with
clinics. Backups are client-side encrypted; keep the crypt password + salt
offline; test a restore quarterly.

## Caveats
- Python 3.14 (`>=3.14,<3.15`) and Node 24 are hard v16 requirements; `uv` is the
  reliable way to get 3.14 on any distro.
- **OCI Always Free Ampere was halved to 2 OCPU / 12 GB total effective
  June 15, 2026** (silently; instances over the limit get shut down). This
  1 OCPU/6 GB VM fits. Oracle's docs are ambiguous on whether PAYG tenancies
  are also capped — verify before assuming you can claim the other half.
- The wkhtmltopdf packaging repo is **archived** (no noble build; the jammy deb
  works on 24.04 via `libssl3t64`, bookworm deb for Debian-based). v16's
  fallback: install `chromium` and set `pdf_generator=chrome`.
- Marley's app folder is `healthcare` (install/target that name); it requires
  erpnext installed on the site first (scripts handle the order).
- Confirm current OCI free-tier limits and app branches (`make branches`) before relying on them.
