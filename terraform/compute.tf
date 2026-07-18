# compute.tf
# ---------------------------------------------------------------------------
# The Ampere A1.Flex ARM instance. shape_config with ocpus + memory_in_gbs is
# how flex shapes are sized. The image is looked up dynamically (newest ARM
# Ubuntu for the chosen version), so no hard-coded image OCID to rot.
# ---------------------------------------------------------------------------

data "oci_core_images" "ubuntu_arm" {
  compartment_id           = var.compartment_ocid
  operating_system         = var.image_operating_system
  operating_system_version = var.image_os_version
  shape                    = "VM.Standard.A1.Flex"
  state                    = "AVAILABLE"
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_instance" "frappe" {
  compartment_id      = var.compartment_ocid
  availability_domain = data.oci_identity_availability_domains.ads.availability_domains[0].name
  display_name        = var.instance_display_name
  shape               = "VM.Standard.A1.Flex"

  shape_config {
    ocpus         = var.instance_ocpus
    memory_in_gbs = var.instance_memory_gbs
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.ubuntu_arm.images[0].id
    boot_volume_size_in_gbs = var.boot_volume_gbs
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.public_subnet.id
    assign_public_ip = true
    hostname_label   = "frappe"
  }

  metadata = {
    ssh_authorized_keys = file(var.ssh_public_key_path)
    # cloud-init: swap, base packages, host firewall, hardening. Kept minimal
    # and idempotent; the heavy Frappe install runs afterwards over SSH via
    # scripts/install-bench.sh so failures are easy to see and re-run.
    user_data = base64encode(file("${path.module}/cloud-init.yaml"))
  }

  # A1 capacity can be scarce. If apply fails with "Out of host capacity",
  # retry, try another availability domain, or switch to a Pay-As-You-Go
  # account for priority (still free within limits).
  timeouts {
    create = "15m"
  }
}
