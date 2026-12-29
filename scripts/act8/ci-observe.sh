#!/usr/bin/env bash
set -euo pipefail
bash scripts/act8/monitor.sh | tee reports/monitor.log
kubectl -n gitops-dev port-forward svc/frontend 13000:3000 & f=$!
kubectl -n gitops-dev port-forward svc/api 14001:4000 & a=$!
kubectl -n monitoring port-forward svc/tempo 13200:3200 & t=$!
kubectl -n monitoring port-forward svc/loki 13100:3100 & l=$!
kubectl -n monitoring port-forward svc/lab-kube-prometheus-stack-prometheus 19090:9090 & p=$!
trap 'kill "$f" "$a" "$t" "$l" "$p" || true' EXIT
sleep 30
curl -fsS -D "$RUNNER_TEMP/headers" localhost:13000/api/contact -H 'Content-Type: application/json' \
  -d '{"name":"Test Portfolio","email":"test@example.org","message":"Exercice de corrélation locale"}'
id=$(awk 'tolower($1)=="x-correlation-id:"{print $2}' "$RUNNER_TEMP/headers" | tr -d '\r')
[[ $id =~ ^[0-9a-f-]{36}$ ]]
for i in {1..30}; do curl -fsS localhost:14001/api/projects >/dev/null; sleep 2; done
curl -fsSG localhost:19090/api/v1/query --data-urlencode 'query=portfolio_requests_total{namespace="gitops-dev"}' | jq -e '.data.result | select(length>0)' | tee reports/prometheus.log
curl -fsSG localhost:13100/loki/api/v1/query_range --data-urlencode "query={namespace=\"gitops-dev\"} |= \"$id\"" | jq -er '.data.result[].values[][1]' | tee reports/loki.log
trace=$(jq -sr 'map(.traceId)|unique|select(length==1)|first' reports/loki.log)
[[ $trace =~ ^[0-9a-f]{32}$ ]]
curl -fsS -H 'Accept: application/json' "localhost:13200/api/traces/$trace" | jq -r '..|objects|.name? // empty' | tee reports/tempo.log
grep -F 'INSERT contact_messages' reports/tempo.log
