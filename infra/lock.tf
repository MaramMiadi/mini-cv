variable "hold_lock" {
  type    = bool
  default = false
}

# Diagnostic only. Keep the state locked while another process tries a plan.
resource "terraform_data" "probe" {
  count = var.hold_lock ? 1 : 0
  provisioner "local-exec" {
    command = "sleep 35"
  }
}
