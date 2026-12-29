#!/usr/bin/env bash
set -euo pipefail
k(){ kubectl -n gitops-dev "$@"; }
kubectl -n argocd get application portfolio-dev -o json | jq -e '.status.sync.status=="Synced" and .status.health.status=="Healthy"'
n=$(k get deploy frontend -o jsonpath='{.spec.replicas}')
k scale deploy/frontend --replicas="$((n+1))"
for i in {1..60}; do
  k get deploy frontend
  if [[ $(k get deploy frontend -o jsonpath='{.spec.replicas}') == "$n" ]]; then
    k rollout status deploy/frontend --timeout=3m
    exit 0
  fi
  sleep 5
done
exit 1
