#!/usr/bin/env bash
set -euo pipefail
source scripts/act8/prepare.sh
registry=192.168.199.166:8443
pub=${1:?Pass the trusted cosign.pub path}
ca=${2:?Pass the Harbor CA path}
openssl pkey -pubin -in "$pub" -noout
curl -fsS --cacert "$ca" "https://$registry/api/v2.0/health"
kubectl get crd certificates.cert-manager.io
sudo grep -Fx 'portfolio-db (enforce)' /sys/kernel/security/apparmor/profiles
helm repo add argo https://argoproj.github.io/argo-helm
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update argo kyverno
helm upgrade --install argocd argo/argo-cd -n argocd --create-namespace --wait --timeout 10m
helm upgrade --install kyverno kyverno/kyverno -n kyverno --create-namespace --wait --timeout 10m --set-file global.caCertificates.data="$ca"
umask 077
export DOCKER_CONFIG=$(mktemp -d)
trap 'rm -f "$DOCKER_CONFIG/config.json"; rmdir "$DOCKER_CONFIG" || true' EXIT
docker login "$registry" -u 'robot$portfolio+deploy'
for ns in kyverno gitops-dev gitops-staging gitops-production; do
  if [[ $ns != kyverno ]]; then prepare "$ns"; fi
  kubectl -n "$ns" create secret generic harbor-read --type=kubernetes.io/dockerconfigjson \
    --from-file=.dockerconfigjson="$DOCKER_CONFIG/config.json" --dry-run=client -o yaml |
    kubectl apply --server-side -f -
done
key=$(openssl pkey -pubin -in "$pub" -pubout)
awk -v key="$key" '/PUBLIC_KEY_HERE/{gsub(/\n/,"\n                      ",key); sub(/PUBLIC_KEY_HERE/,key)}1' delivery/verify.yaml | kubectl apply -f -
kubectl wait --for=condition=Ready clusterpolicy/portfolio-signatures --timeout=120s
kubectl apply -f delivery/applications.yaml
kubectl -n argocd get applications
