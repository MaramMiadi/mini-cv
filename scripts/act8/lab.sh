#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
source scripts/act8/prepare.sh
helm version
helm lint chart --strict | tee reports/lint.log
prepare portfolio-helm
h=(portfolio chart -n portfolio-helm -f chart/lab.yaml --wait --timeout 5m)
helm install "${h[@]}" | tee reports/install.log
kubectl -n portfolio-helm get pods,svc | tee -a reports/install.log
sed -e 's/^  frontend: 1$/  frontend: 2/' -e 's/^  api: 1$/  api: 2/' chart/values.yaml > reports/values.yaml
helm upgrade "${h[@]}" -f reports/values.yaml -f chart/lab.yaml
kubectl -n portfolio-helm get pods | tee reports/upgrade.log
helm rollback portfolio 1 -n portfolio-helm --wait
helm history portfolio -n portfolio-helm | tee reports/history.log
prepare portfolio-dev
(cd k8s && kubectl apply -k overlays/dev) | tee reports/dev.log
for app in db api frontend; do
  kubectl -n portfolio-dev rollout status deploy/$app --timeout=5m
done
kubectl -n portfolio-dev get pods,svc | tee -a reports/dev.log
