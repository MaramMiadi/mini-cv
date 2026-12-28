#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
extra=""
if [[ ${1:-} == hubble ]]; then
  extra="--flannel-backend=none --disable-network-policy --disable=traefik"
fi
args=()
if command -v docker >/dev/null; then args+=(-e docker_preinstalled=true); fi
ansible-playbook -i localhost, -c local ansible/k3s.yml "${args[@]}" -e "{\"k3s_flags\":\"$extra\"}" | tee reports/ansible.log
umask 077
sudo cat /etc/rancher/k3s/k3s.yaml > "$KUBECONFIG"
kubectl get nodes
kubectl get pods -A
