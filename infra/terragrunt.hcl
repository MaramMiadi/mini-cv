locals {
  env = get_env("LAB_ENV", "dev")
}
inputs = { environment = local.env }
terraform {
  extra_arguments "state" {
    commands  = ["init"]
    arguments = ["-backend-config=key=${local.env}/terraform.tfstate", "-reconfigure"]
  }
}
