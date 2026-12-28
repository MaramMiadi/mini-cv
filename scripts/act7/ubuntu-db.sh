#!/usr/bin/env bash
# Opt-in recovery for the Ubuntu 26 stacked AppArmor signal denial.
set -euo pipefail
cd "$(dirname "$0")/../.."
export KUBECONFIG="$HOME/.kube/portfolio-lab"
k(){ kubectl -n portfolio "$@"; }
[[ $(kubectl get nodes -o name) == "node/$(hostname -s)" ]] || {
  echo "Run on the sole K3s node with its local kubeconfig." >&2
  exit 1
}
[[ $(k get pvc db -o jsonpath='{.status.phase}') == Bound ]]
src=k8s/apparmor/portfolio-db
dest=/etc/apparmor.d/portfolio-db
if sudo test -e "$dest" && ! sudo cmp -s "$src" "$dest"; then
  echo "Existing profile differs, review $dest before proceeding." >&2
  exit 1
fi
sudo apparmor_parser -Q -T "$src"
sudo install -o root -g root -m 0644 "$src" "$dest"
sudo apparmor_parser -r -T "$dest"
sudo grep -Fx 'portfolio-db (enforce)' /sys/kernel/security/apparmor/profiles
k patch deployment db --type=strategic -p '{
  "spec":{"template":{"spec":{"containers":[{"name":"db","securityContext":{
    "appArmorProfile":{"type":"Localhost","localhostProfile":"portfolio-db"}
  }}]}}}
}'
k rollout status deployment/db --timeout=240s || {
  k get pods,pvc
  k logs deployment/db --tail=25 || true
  exit 1
}
k exec deployment/db -- cat /proc/1/attr/current
k exec deployment/db -- psql -X -v ON_ERROR_STOP=1 -U portfolio_user -d portfolio -c 'SELECT pg_is_in_recovery();' -c 'CHECKPOINT;'
k get pods,pvc
