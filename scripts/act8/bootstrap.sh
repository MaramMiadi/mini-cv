#!/usr/bin/env bash
set -euo pipefail
source scripts/act8/prepare.sh
registry=192.168.199.166:8443
pub=${1:?Pass the trusted cosign.pub path}
ca=${2:?Pass the Harbor CA path}
mode=${3:-all}
case "$mode" in all|--kyverno-only) ;; *) exit 2 ;; esac
openssl pkey -pubin -in "$pub" -noout
curl -fsS --cacert "$ca" "https://$registry/api/v2.0/health"
if [[ $mode == all ]]; then
  kubectl get crd certificates.cert-manager.io
  sudo grep -Fx 'portfolio-db (enforce)' /sys/kernel/security/apparmor/profiles
fi
chart=${KYVERNO_CHART:-kyverno/kyverno}
if [[ $chart == kyverno/kyverno ]]; then
  helm repo add kyverno https://kyverno.github.io/kyverno/
  helm repo update kyverno
fi
# Kyverno 1.20 no longer enforces kyverno.io/v1 ClusterPolicy.
bundle=$(mktemp)
trap 'rm -f "$bundle"' EXIT
cat /etc/ssl/certs/ca-certificates.crt > "$bundle"
openssl x509 -in "$ca" >> "$bundle"
# Single-node lab: keep the full trust bundle outside the Helm release Secret.
trust=/etc/rancher/k3s/portfolio-kyverno-ca.crt
sudo install -o root -g root -m 0644 "$bundle" "$trust"
helm upgrade --install kyverno "$chart" --version 3.9.2 -n kyverno \
  --create-namespace --reset-values --wait --timeout 10m \
  --set global.image.registry=ghcr.io \
  --set-string global.caCertificates.volume.hostPath.path="$trust" \
  --set global.caCertificates.volume.hostPath.type=File
if [[ $mode == --kyverno-only ]]; then
  bash scripts/act8/harbor-read.sh kyverno gitops-dev
else
  for ns in gitops-dev gitops-staging gitops-production; do prepare "$ns"; done
  bash scripts/act8/harbor-read.sh kyverno gitops-dev gitops-staging gitops-production
fi
key=$(openssl pkey -pubin -in "$pub" -pubout)
awk -v key="$key" '/PUBLIC_KEY_HERE/{gsub(/\n/,"\n                      ",key); sub(/PUBLIC_KEY_HERE/,key)}1' delivery/verify.yaml | kubectl apply -f -
kubectl wait --for=condition=Ready clusterpolicy/portfolio-signatures --timeout=120s
kubectl get clusterpolicy portfolio-signatures
if [[ $mode == --kyverno-only ]]; then exit 0; fi
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update argo
helm upgrade --install argocd argo/argo-cd -n argocd --create-namespace --wait --timeout 10m
kubectl apply -f delivery/applications.yaml
kubectl -n argocd get applications
