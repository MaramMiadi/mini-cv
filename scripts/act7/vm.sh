#!/usr/bin/env bash
set -euo pipefail
cd lab
test ! -e .vagrant || { echo "Use a fresh checkout for this disposable VM"; exit 1; }
cycle(){
  vagrant up --provider="${VAGRANT_DEFAULT_PROVIDER:-libvirt}"
  vagrant ssh -c 'hostname; docker --version; sudo k3s kubectl get nodes; sudo k3s kubectl get ns kube-system -o jsonpath="{.metadata.uid}"'
}
cycle
vagrant destroy -f
cycle
if [[ ${GITHUB_ACTIONS:-} == true ]]; then vagrant destroy -f; fi
