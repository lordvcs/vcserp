# provider.tf
# ---------------------------------------------------------------------------
# OCI provider configuration.
#
# Authentication uses API key signing. Generate the key pair and grab the
# OCIDs from the OCI Console:  Profile -> User Settings -> API Keys -> Add.
# The "Configuration file preview" OCI shows you maps 1:1 to the variables
# in variables.tf (tenancy_ocid, user_ocid, fingerprint, private_key_path,
# region).
# ---------------------------------------------------------------------------

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 5.0.0"
    }
  }

  # Local state is fine for a single operator. If you later want shared/remote
  # state, an OCI Object Storage bucket via the "http"/"s3-compatible" backend
  # works well. Keep terraform.tfstate OUT of git (see .gitignore) — it holds
  # secrets.
}

provider "oci" {
  tenancy_ocid     = var.tenancy_ocid
  user_ocid        = var.user_ocid
  fingerprint      = var.fingerprint
  private_key_path = var.private_key_path
  region           = var.region
}
