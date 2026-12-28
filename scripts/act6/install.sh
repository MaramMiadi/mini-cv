#!/usr/bin/env bash
set -euo pipefail
[[ $(uname -sm) == "Linux x86_64" ]]
mkdir -p "$HOME/.local/bin" reports
export PATH="$HOME/.local/bin:$PATH"
tmp=$(mktemp -d)
cd "$tmp"
download() { curl --retry 3 -fsSLO "$1"; }
install_zip() {
  download "$1/$2"
  download "$1/$3"
  grep -F "$2" "$3" | sha256sum -c -
  unzip -oq "$2" "$4" -d "$HOME/.local/bin"
  "$4" version
}
case "$1" in
  terraform|terragrunt)
    install_zip https://releases.hashicorp.com/terraform/1.14.5 terraform_1.14.5_linux_amd64.zip terraform_1.14.5_SHA256SUMS terraform
    if [[ "$1" == terragrunt ]]; then
      base=https://github.com/gruntwork-io/terragrunt/releases/download/v1.2.4
      download "$base/terragrunt_linux_amd64"
      download "$base/SHA256SUMS"
      grep -E ' terragrunt_linux_amd64$' SHA256SUMS | sha256sum -c -
      install -m 755 terragrunt_linux_amd64 "$HOME/.local/bin/terragrunt"
      terragrunt --version
    fi ;;
  tofu)
    install_zip https://github.com/opentofu/opentofu/releases/download/v1.11.5 tofu_1.11.5_linux_amd64.zip tofu_1.11.5_SHA256SUMS tofu ;;
  *) exit 2 ;;
esac
