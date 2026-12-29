#!/usr/bin/env bash
set -euo pipefail
[[ ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
python3 -m venv "$RUNNER_TEMP/screens"
"$RUNNER_TEMP/screens/bin/pip" install -q playwright==1.55.0
kubectl -n argocd port-forward svc/argocd-server 18443:443 >/dev/null & a=$!
kubectl -n monitoring port-forward svc/lab-grafana 13001:80 >/dev/null & g=$!
trap 'kill "$a" "$g" || true' EXIT
sleep 4
kubectl -n argocd get applications -o custom-columns='APPLICATION:.metadata.name,REVISION:.status.sync.revision,SYNC:.status.sync.status,HEALTH:.status.health.status' | tee reports/revision.log
kubectl -n gitops-dev get deployment frontend | tee -a reports/revision.log
rc=0
"$RUNNER_TEMP/screens/bin/python" scripts/act8/screens.py argo || rc=1
if [[ -s reports/loki.log ]]; then
  "$RUNNER_TEMP/screens/bin/python" scripts/act8/screens.py grafana "$(jq -sr 'first.correlationId' reports/loki.log)" "$(jq -sr 'first.traceId' reports/loki.log)" || rc=1
else
  rc=1
fi
exit "$rc"
