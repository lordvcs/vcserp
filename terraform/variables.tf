# variables.tf
# ---------------------------------------------------------------------------
# All inputs. Fill real values in terraform.tfvars (copy the .example file).
# ---------------------------------------------------------------------------

# ---- OCI auth ----
variable "tenancy_ocid" {
  type        = string
  description = "OCID of your tenancy."
}

variable "user_ocid" {
  type        = string
  description = "OCID of the user whose API key you are using."
}

variable "fingerprint" {
  type        = string
  description = "Fingerprint of the uploaded API public key."
}

variable "private_key_path" {
  type        = string
  description = "Local path to the API private key (.pem)."
}

variable "region" {
  type        = string
  description = "Home region with Ampere A1 capacity, e.g. ap-mumbai-1, ap-hyderabad-1, ap-singapore-1, eu-frankfurt-1."
}

variable "compartment_ocid" {
  type        = string
  description = "Compartment for resources. Tenancy (root) OCID is fine if you have no sub-compartment."
}

# ---- Instance sizing ----
# Always Free Ampere A1 is 2 OCPU / 12 GB TOTAL (halved by Oracle effective
# June 15, 2026). We target ONE VM at 1 OCPU / 6 GB. Oracle's docs are
# ambiguous on whether PAYG tenancies are also capped — verify before
# assuming you can reclaim the other half of the budget.
variable "instance_ocpus" {
  type        = number
  default     = 1
  description = "OCPUs. 1 leaves room for a second free VM; 2 uses the whole free budget."
}

variable "instance_memory_gbs" {
  type        = number
  default     = 6
  description = "RAM in GB. Keep ocpus:memory at 1:6 for Ampere A1."
}

variable "boot_volume_gbs" {
  type        = number
  default     = 50
  description = "Boot volume GB. Free tier gives 200 GB total block storage."
}

# ---- OS image ----
# Ubuntu 24.04 (noble) arm64. v16 needs Python 3.14 which NO distro ships in
# stable repos yet, so install-bench.sh installs 3.14 via `uv` regardless of base.
variable "image_operating_system" {
  type        = string
  default     = "Canonical Ubuntu"
  description = "OS family for image lookup."
}

variable "image_os_version" {
  type        = string
  default     = "24.04"
  description = "OS version. 24.04 = modern base (MariaDB 10.11+, Node-friendly)."
}

# ---- SSH / access ----
variable "ssh_public_key_path" {
  type        = string
  description = "Local path to the SSH PUBLIC key authorized on the VM."
}

variable "allowed_ssh_cidr" {
  type        = string
  default     = "0.0.0.0/0"
  description = "CIDR allowed on port 22. Lock to your IP/32 in production."
}

variable "instance_display_name" {
  type        = string
  default     = "frappe-physio"
  description = "Display name / hostname label."
}
