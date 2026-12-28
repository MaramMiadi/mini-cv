#!/usr/bin/env bash
set -euo pipefail
k(){ kubectl -n portfolio-dev "$@"; }
{
  old=$(k get pod -l app=api -o jsonpath='{.items[0].metadata.name}')
  k get pods -l app=api
  k delete pod "$old" --timeout=90s
  k rollout status deploy/api --timeout=180s
  k wait --for=condition=Ready pods -l app=api --timeout=120s
  k get pods -l app=api
  test "$(k get pod -l app=api -o jsonpath='{.items[0].metadata.name}')" != "$old"
} | tee reports/replacement.log
