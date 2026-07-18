# outputs.tf

output "public_ip" {
  description = "Public IP of the Frappe VM. Point your clinic DNS A records here."
  value       = oci_core_instance.frappe.public_ip
}

output "ssh_command" {
  description = "Ready-to-use SSH command (default Ubuntu user)."
  value       = "ssh ubuntu@${oci_core_instance.frappe.public_ip}"
}

output "instance_shape" {
  value = "${oci_core_instance.frappe.shape} (${var.instance_ocpus} OCPU / ${var.instance_memory_gbs} GB)"
}

output "image_used" {
  value = data.oci_core_images.ubuntu_arm.images[0].display_name
}
