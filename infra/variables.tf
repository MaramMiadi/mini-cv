variable "environment" {
  type = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Unknown lab environment."
  }
}
variable "endpoint" {
  default = "http://127.0.0.1:4566"
  validation {
    condition     = var.endpoint == "http://127.0.0.1:4566"
    error_message = "Local emulator only."
  }
}
