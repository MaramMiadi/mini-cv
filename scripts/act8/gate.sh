#!/usr/bin/env bash
set -euo pipefail
test -s reports/staging.synced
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
cp reports/staging.synced reports/k6.passed
