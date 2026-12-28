#!/usr/bin/env bash
set -euo pipefail
kubectl create namespace portfolio
kubectl create namespace portfolio-opa
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo add gatekeeper https://open-policy-agent.github.io/gatekeeper/charts
helm install kyverno kyverno/kyverno --version 3.5.2 -n kyverno --create-namespace --wait --timeout 6m
kubectl apply -f k8s/policies/guardrails.yaml
kubectl wait --for=condition=Ready clusterpolicy/portfolio-guardrails --timeout=100s
sleep 10
trial(){
  echo "Admission test: $1"
  if kubectl -n "$2" create --dry-run=server -f "$3" >reports/"$1".log 2>&1; then
    echo "Expected rejection"; exit 1
  fi
  cat reports/"$1".log
  grep -Eq "$4" reports/"$1".log
}
kubectl create -n portfolio --dry-run=server -f k8s/base/deployment-api.yaml
for field in latest privileged root resources; do
  case $field in
    latest) filter='.spec.template.spec.containers[0].image="nginx:latest"' ;;
    privileged) filter='.spec.template.spec.containers[0].securityContext |= (del(.allowPrivilegeEscalation) | .privileged=true)' ;;
    root) filter='.spec.template.spec.containers[0].securityContext.runAsNonRoot=false' ;;
    resources) filter='del(.spec.template.spec.containers[0].resources)' ;;
  esac
  kubectl -n portfolio create --dry-run=client -f k8s/base/deployment-api.yaml -o json | jq "$filter" > "$RUNNER_TEMP/bad.json"
  trial "$field" portfolio "$RUNNER_TEMP/bad.json" 'portfolio-guardrails|require-hardened-pods'
done
helm install gatekeeper gatekeeper/gatekeeper -n gatekeeper-system --create-namespace --wait
kubectl apply -f k8s/policies/template.yaml
for i in {1..45};do kubectl get crd portfoliotags.constraints.gatekeeper.sh >/dev/null 2>&1 && break; sleep 2;done
kubectl apply -f k8s/policies/constraint.yaml
sleep 10
kubectl -n portfolio-opa create deployment wrong --image=nginx:latest --dry-run=client -o json > "$RUNNER_TEMP/wrong.json"
trial gatekeeper portfolio-opa "$RUNNER_TEMP/wrong.json" 'Forbidden latest tag'
