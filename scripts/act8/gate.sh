#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p reports
rm -f reports/k6.passed
if [[ ${1:-} == --lab ]]; then
  export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/portfolio-lab}"
  revision=$(git -C "${GITOPS_DIR:-$HOME/portfolio-gitops}" rev-parse HEAD)
else
  test -s reports/staging.synced
  revision=$(cat reports/staging.synced)
fi
check_staging() {
  kubectl -n argocd get application portfolio-staging -o json |
    jq -e --arg rev "$revision" '.status.sync.revision==$rev and .status.sync.status=="Synced" and .status.health.status=="Healthy"' >/dev/null ||
    { echo "STAGING doit être Synced et Healthy à la révision $revision" >&2; return 1; }
  for app in api frontend; do
    local dev staging
    dev=$(kubectl -n gitops-dev get deploy "$app" -o jsonpath='{.spec.template.spec.containers[0].image}')
    staging=$(kubectl -n gitops-staging get deploy "$app" -o jsonpath='{.spec.template.spec.containers[0].image}')
    [[ $staging == "$dev" && $staging == "192.168.199.166:8443/portfolio/$app@"* && ${staging#*@} =~ ^sha256:[0-9a-f]{64}$ ]] ||
      { echo "Digest absent ou différent pour $app" >&2; return 1; }
    kubectl -n gitops-staging rollout status "deploy/$app" --timeout=60s
    echo "DEV = STAGING : $staging"
  done
}
check_staging
kubectl -n gitops-staging port-forward svc/api :4000 >reports/forward.log 2>&1 &
pid=$!
trap 'kill "$pid" || true' EXIT
for i in {1..20}; do
  grep -q '127.0.0.1:' reports/forward.log && break
  sleep 1
done
port=$(sed -n 's/^Forwarding from 127.0.0.1:\([0-9]*\).*/\1/p' reports/forward.log | head -1)
[[ $port =~ ^[0-9]+$ ]]
docker run --rm --network host -i -e BASE_URL="http://127.0.0.1:$port" grafana/k6:1.4.2 run - < monitoring/staging.js | tee reports/k6.log
check_staging
printf '%s\n' "$revision" > reports/k6.passed
echo "k6 OK — STAGING $revision"
