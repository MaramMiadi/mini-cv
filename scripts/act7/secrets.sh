#!/usr/bin/env bash
set -euo pipefail
k(){ kubectl -n portfolio "$@"; }
v(){ kubectl -n vault "$@"; }
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo add external-secrets https://charts.external-secrets.io
helm repo add sealed https://bitnami-labs.github.io/sealed-secrets
helm install vault hashicorp/vault -n vault --create-namespace --set server.dev.enabled=true --set injector.enabled=false --wait
v create deployment floci --image=floci/floci:2.7.0
v expose deployment floci --port=4566
v rollout status deployment/floci --timeout=120s
helm install eso external-secrets/external-secrets -n eso --create-namespace -f k8s/secrets/eso.yaml --wait
helm install sealed-secrets-controller sealed/sealed-secrets -n kube-system --set fullnameOverride=sealed-secrets-controller --wait
ver=0.41.2
curl -fsSL --retry 3 "https://github.com/bitnami-labs/sealed-secrets/releases/download/v$ver/kubeseal-$ver-linux-amd64.tar.gz" | tar -xz -C "$RUNNER_TEMP" kubeseal
openssl rand -hex 24 | k create secret generic sealed-demo --from-file=token=/dev/stdin --dry-run=client -o json | "$RUNNER_TEMP/kubeseal" --format yaml >reports/sealed-demo.yaml
k apply -f reports/sealed-demo.yaml
k wait sealedsecret/sealed-demo --for=condition=Synced --timeout=90s
k get secret sealed-demo
vaultcmd(){ v exec -i vault-0 -- vault "$@"; }
write_secret(){ openssl rand -hex 24 | vaultcmd kv put secret/portfolio/api token=- >/dev/null; }
write_secret
echo 'path "secret/data/portfolio/api" { capabilities = ["read"] }' | vaultcmd policy write portfolio -
vaultcmd token create -policy=portfolio -ttl=30m -field=token | k create secret generic vault-reader --from-file=token=/dev/stdin
k create secret generic local-aws --from-literal=access=test --from-literal=secret=test
v port-forward svc/floci 14566:4566 >/dev/null &
pf=$!
trap 'kill "$pf" 2>/dev/null || true' EXIT
sleep 4
AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test aws --endpoint-url http://127.0.0.1:14566 --region us-east-1 secretsmanager create-secret --name portfolio-demo --secret-string simulation --query Name
k apply -f k8s/secrets/external.yaml
k wait externalsecret --all --for=condition=Ready --timeout=150s || { k describe externalsecret; exit 1; }
k get secretstore,externalsecret
test "$(k get secret floci-demo -o jsonpath='{.data.demo}' | base64 -d)" = simulation
k patch deploy api --patch-file=k8s/secrets/patch.yaml
k rollout status deploy/api --timeout=180s
probe(){ k exec deploy/api -- node -e 'fetch("http://127.0.0.1:4000/api/health").then(r=>r.json()).then(r=>console.log(r.secretGeneration))'; }
first=$(probe)
test "$first" = 1
write_secret
for i in {1..50}; do
  if [[ $(probe) == 2 ]]; then
    echo "Vault -> ESO -> Secret -> Express: generation 1 -> 2"
    k get secret api-vault floci-demo sealed-demo
    exit 0
  fi
  sleep 4
done
exit 1
