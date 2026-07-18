# Headless rclone → Google Drive (encrypted) setup

Patient records must be **client-side encrypted** before they touch Google Drive.
We use rclone's `crypt` remote wrapping a `drive` remote. Google only ever
stores unreadable blobs; only you hold the key.

## 0. Install rclone (on the ARM server)
```bash
curl https://rclone.org/install.sh | sudo bash
rclone version   # confirm arm64 build
```

## 1. Create your OWN Google OAuth client (recommended)
rclone's shared client is heavily rate-limited. Make your own:
- Go to console.cloud.google.com → new project.
- Enable the **Google Drive API**.
- Create an **OAuth client ID** of type **Desktop app**.
- Note the `client_id` and `client_secret`.
(Add yourself as a test user on the OAuth consent screen so the token doesn't
expire every 7 days; or publish the app.)

## 2. Authorize on a machine WITH a browser (your local box)
The server has no browser, so mint the token locally and paste it over:
```bash
# On your LOCAL machine (has a browser):
rclone authorize "drive" --auth-no-open-browser
# ...opens/prints a Google login URL. Approve, then rclone prints a token blob.
# Copy the entire {"access_token":...} JSON.
```

## 3. Configure the drive remote on the SERVER
```bash
rclone config
# n) New remote
#   name>   gdrive
#   Storage> drive
#   client_id>     <your client_id>
#   client_secret> <your client_secret>
#   scope>         1   (drive - full access)
#   Use auto config?  n   (headless)
#   config_token>  <paste the JSON token from step 2>
#   Configure as Shared Drive?  n
# y) keep
```
Test:
```bash
rclone mkdir gdrive:frappe-backups
rclone lsd gdrive:
```

## 4. Add the crypt layer (this is what encrypts)
```bash
rclone config
# n) New remote
#   name>   gdrive-crypt
#   Storage> crypt
#   remote>  gdrive:frappe-backups
#   filename_encryption>       standard
#   directory_name_encryption> true
#   Password> y (type your own or generate) — STORE THIS SAFELY
#   Salt (password2)> y (type/generate a DIFFERENT one) — STORE THIS SAFELY
# y) keep
```

## 5. Verify round-trip
```bash
echo "hello" > /tmp/t.txt
rclone copy /tmp/t.txt gdrive-crypt:selftest
rclone cat gdrive-crypt:selftest/t.txt      # should print: hello
# In the Google Drive web UI the file/folder names are scrambled — good.
```

## 6. How backup.sh retains data in the cloud
`backup.sh` uses `rclone copy` (never `sync`) so local pruning can't delete
cloud history, then trims the cloud copy **by age** independently:
```bash
rclone delete "gdrive-crypt:<host>/<site>" --min-age 32d --drive-use-trash=false
rclone rmdirs "gdrive-crypt:<host>" --leave-root
```
- crypt preserves file modtimes via the underlying Drive remote, so `--min-age`
  filters correctly through the encryption layer.
- `--drive-use-trash=false` matters: rclone defaults to trashing, and **trashed
  files still count against your Drive quota**. Without it, "pruned" backups
  quietly fill your Drive until you empty the trash (`rclone cleanup gdrive:`).
- First rollout: run the delete once with `--dry-run` to sanity-check what
  would be removed.

## ‼️ CRITICAL
- Back up `~/.config/rclone/rclone.conf` AND the crypt password + salt to a
  password manager and an offline copy. **Lose them and every backup is
  permanently undecryptable** — no one can recover it.
- Consider a second crypt remote to a different provider (e.g. Backblaze B2)
  for redundancy — one cloud account lockout shouldn't lose all backups.
- Test a restore quarterly (pull a set, `bench restore` on the dev box).
