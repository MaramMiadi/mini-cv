#!/usr/bin/env bash
set -euo pipefail
set +x
umask 077
cd "$(dirname "$0")/../.."
export KUBECONFIG="$HOME/.kube/portfolio-lab"
name=portfolio-jenkins-read
out="$HOME/.kube/jenkins-act8.conf"
kubectl get node ubuntu-server
kubectl apply -f delivery/lab-read.yaml
tmp=$(mktemp "$HOME/.kube/.lab-read.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
# Only the endpoint and public CA are copied from the operator context.
cluster=$(kubectl config view --minify --flatten --raw -o json |
  jq -ce '.clusters[0].cluster | {server,"certificate-authority-data"} |
    select((.server|startswith("https://")) and (."certificate-authority-data"|length>0))')
kubectl -n gitops-dev create token "$name" --duration=8h -o json |
  jq -e --argjson cluster "$cluster" '
    (.status.expirationTimestamp | "Expiration UTC : " + . | stderr | empty),
    (.status.token | select(type=="string" and length>0) |
      {apiVersion:"v1",kind:"Config",clusters:[{name:"lab",cluster:$cluster}],
       contexts:[{name:"lab",context:{cluster:"lab",user:"jenkins"}}],
       "current-context":"lab",users:[{name:"jenkins",user:{token:.}}]})' > "$tmp"
echo
export KUBECONFIG="$tmp"
for env in dev staging production; do
  kubectl -n argocd get applications.argoproj.io "portfolio-$env" -o name
  for app in api frontend; do
    kubectl -n "gitops-$env" rollout status "deployment/$app" --timeout=30s
  done
done
kubectl -n gitops-staging get service api -o name
kubectl -n gitops-staging auth can-i create pods --subresource=portforward
for ns in argocd gitops-dev gitops-staging gitops-production; do
  for check in "get secrets" "patch deployments.apps/api"; do
    read -r verb resource <<< "$check"
    answer=$(kubectl -n "$ns" auth can-i "$verb" "$resource" || true)
    [[ $answer == no ]] || { echo "Droit inattendu ou contrôle impossible : $ns $check" >&2; exit 1; }
  done
done
mv -fT "$tmp" "$out"
echo "lab-read OK — $out"
