#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
image=192.168.199.166:8443/portfolio/unsigned-test:${1:?existing unsigned tag}
if kubectl -n gitops-dev run unsigned-check --restart=Never --image="$image" --dry-run=server \
  --overrides='{"spec":{"imagePullSecrets":[{"name":"harbor-read"}]}}' >reports/rejection.log 2>&1; then
  echo "Unsigned image admitted"; exit 1
fi
cat reports/rejection.log
grep -q 'portfolio-signatures' reports/rejection.log
grep -Ei 'no signatures|signature[s]? not found|no matching signatures' reports/rejection.log
! grep -Ei 'x509|unauthorized|manifest unknown|timeout|connection refused' reports/rejection.log
