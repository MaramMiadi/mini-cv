#!/usr/bin/env bash
set -euo pipefail
k(){ kubectl -n gitops-dev "$@"; }
app(){ kubectl -n argocd get application portfolio-dev -o json; }
revision=$(app | jq -er 'select(.spec.destination.namespace=="gitops-dev" and .spec.syncPolicy.automated.selfHeal==true and .status.sync.status=="Synced" and .status.health.status=="Healthy") | .status.sync.revision | select(length>0)') ||
  { echo "DEV doit être Synced, Healthy et configuré en self-healing" >&2; exit 1; }
n=$(k get deploy frontend -o jsonpath='{.spec.replicas}')
[[ $n =~ ^[1-9][0-9]*$ ]]
echo "Avant | portfolio-dev Synced Healthy | Git $revision | frontend $n"
k scale deploy/frontend --current-replicas="$n" --replicas="$((n+1))"
echo "Modification manuelle du frontend acceptée : $n -> $((n+1))"
for i in {1..60}; do
  state=$(app)
  [[ $(jq -r '.status.sync.revision' <<<"$state") == "$revision" ]] ||
    { echo "Révision Git modifiée pendant le test" >&2; exit 1; }
  count=$(k get deploy frontend -o jsonpath='{.spec.replicas}')
  printf '%s | frontend=%s | ' "$(date -u +%T)" "$count"
  jq -r '[.status.sync.status,.status.health.status] | join(" ")' <<<"$state"
  if [[ $count == "$n" ]] && jq -e '.status.sync.status=="Synced" and .status.health.status=="Healthy"' <<<"$state" >/dev/null; then
    k rollout status deploy/frontend --timeout=3m
    k get deploy frontend
    app | jq -er --arg rev "$revision" 'select(.status.sync.revision==$rev and .status.sync.status=="Synced" and .status.health.status=="Healthy") | "Après | portfolio-dev Synced Healthy | Git "+.status.sync.revision'
    exit 0
  fi
  sleep 5
done
exit 1
