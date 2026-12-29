#!/usr/bin/env bash
set -euo pipefail
registry=192.168.199.166:8443
robot='robot$portfolio+deploy'
case ${HARBOR_ROBOT:-deploy} in
  deploy) ;;
  deploy1) robot+=1 ;;
  *) echo "Expected HARBOR_ROBOT=deploy or deploy1" >&2; exit 2 ;;
esac
if (( $# == 0 )); then set -- gitops-dev; fi
for ns in "$@"; do
  case "$ns" in
    kyverno|gitops-dev|gitops-staging|gitops-production) ;;
    *) echo "Unexpected namespace" >&2; exit 2 ;;
  esac
done
umask 077
DOCKER_CONFIG=$(mktemp -d)
export DOCKER_CONFIG
trap 'rm -f "$DOCKER_CONFIG/config.json"; rmdir "$DOCKER_CONFIG" || true' EXIT
docker login "$registry" -u "$robot"
for ns in "$@"; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n "$ns" create secret generic harbor-read --type=kubernetes.io/dockerconfigjson \
    --from-file=.dockerconfigjson="$DOCKER_CONFIG/config.json" --dry-run=client -o yaml |
    kubectl apply --server-side -f -
  kubectl -n "$ns" get secret harbor-read
done
