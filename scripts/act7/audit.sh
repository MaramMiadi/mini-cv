#!/usr/bin/env bash
set -euo pipefail
kubectl create ns portfolio
kubectl -n portfolio create deploy web --image=nginx:stable-alpine
kubectl -n portfolio rollout status deploy/web --timeout=120s
helm repo add aqua https://aquasecurity.github.io/helm-charts/
helm install trivy-operator aqua/trivy-operator -n trivy-system --create-namespace --set targetNamespaces=portfolio --set trivy.ignoreUnfixed=false --wait
for i in {1..80}; do
  if [[ -n $(kubectl get vulnerabilityreports -n portfolio -o name) ]];then break;fi
  sleep 5
done
kubectl get vulnerabilityreports -A | tee reports/vulnerabilities.log
kubectl get vulnerabilityreports -n portfolio -o json | jq -e '.items[0].report | select(. !=null) | .summary,([.vulnerabilities[]? | {vulnerabilityID,resource,severity}] | .[:6])' | tee -a reports/vulnerabilities.log
curl -fsSL --retry 3 https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz | tar -xz -C "$RUNNER_TEMP" trivy
"$RUNNER_TEMP/trivy" config --format json --output "$RUNNER_TEMP/config.json" k8s/base
"$RUNNER_TEMP/trivy" k8s --scanners misconfig --include-namespaces portfolio --report summary --format json --output "$RUNNER_TEMP/cluster.json" --timeout 8m
for scan in config cluster; do
  echo "$scan"
  jq '[..|objects|.Misconfigurations? // empty | .[] | .ID] | group_by(.)|map({id:.[0],count:length})' "$RUNNER_TEMP/$scan.json" | tee "reports/$scan.log"
done
