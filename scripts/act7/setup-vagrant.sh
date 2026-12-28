#!/usr/bin/env bash
set -euo pipefail
sudo apt-get update -qq
sudo apt-get install -y -qq libvirt-daemon-system libvirt-dev qemu-kvm build-essential pkg-config libxml2-dev libxslt1-dev
sudo systemctl start libvirtd
sudo usermod -aG libvirt,kvm "$USER"
curl -fsSL --retry 3 https://releases.hashicorp.com/vagrant/2.4.9/vagrant_2.4.9-1_amd64.deb -o "$RUNNER_TEMP/vagrant.deb"
sudo apt-get install -y "$RUNNER_TEMP/vagrant.deb"
vagrant plugin install vagrant-libvirt
sg libvirt -c 'bash scripts/act7/vm.sh'
