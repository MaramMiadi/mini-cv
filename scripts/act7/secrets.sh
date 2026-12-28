#!/usr/bin/env bash
set -euo pipefail
k(){ kubectl -n portfolio "$@"; }
v(){ kubectl -n vault "$@"; }
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo add external-secrets https://charts.external-secrets.io
helm install vault hashicorp/vault -n vault --create-namespace --set server.dev.enabled=true --set injector.enabled=false --wait
# On this single-node Flannel lab only expose Floci on the Pod bridge.
bridge=$(ip -4 -o addr show dev cni0 | awk '{print $4}' | cut -d/ -f1)
test -n "$bridge"
endpoint="http://$bridge:4566"
docker run -d --name act7-floci -p "$bridge:4566:4566" floci/floci:2.7.0
curl -sS --retry 20 --retry-all-errors --retry-delay 2 "$endpoint/" -o /dev/null
AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test aws --endpoint-url "$endpoint" --region us-east-1 secretsmanager create-secret --name portfolio-demo --secret-string simulation --query Name
sed "s|FLOCI_URL|$endpoint|g" k8s/secrets/eso.yaml | helm install eso external-secrets/external-secrets -n eso --create-namespace -f - --wait
ver=0.41.2
release="https://github.com/bitnami/sealed-secrets/releases/download/v$ver"
curl -fsSL --retry 3 "$release/controller.yaml" | kubectl apply -f -
kubectl -n kube-system rollout status deployment/sealed-secrets-controller --timeout=150s
curl -fsSL --retry 3 "$release/kubeseal-$ver-linux-amd64.tar.gz" | tar -xz -C "$RUNNER_TEMP" kubeseal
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
