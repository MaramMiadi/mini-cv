#!/usr/bin/env bash
# Q210: publish a candidate without changing the GitOps state.
set -euo pipefail
cd "$(dirname "$0")/../.."
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/portfolio-lab}"
export SSL_CERT_FILE="$HOME/kyverno-ca.crt"
keys="$HOME/cosign-act8"
registry=192.168.199.166:8443
repo="$registry/portfolio/api"
[[ $(git branch --show-current) == act8 && -z $(git status --porcelain -- nextjs-cv/api) ]] ||
  { echo "Utiliser la branche act8 sans changements dans l'API" >&2; exit 1; }
for file in "$keys/cosign.key" "$keys/cosign.pub" "$SSL_CERT_FILE"; do
  [[ -s $file ]] || { echo "Fichier absent : $file" >&2; exit 1; }
done
df -h /
kubectl -n gitops-dev get secret harbor-read
kubectl wait --for=condition=Ready clusterpolicy/portfolio-signatures --timeout=30s
old=$(kubectl -n gitops-dev get deploy api -o jsonpath='{.spec.template.spec.containers[0].image}')
[[ $old == "$repo@sha256:"* ]]
revision=$(git rev-parse HEAD)
umask 077
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export DOCKER_CONFIG="$tmp/docker"
mkdir "$DOCKER_CONFIG"
docker login "$registry" -u 'robot$portfolio+github-actions'
docker buildx build --platform linux/amd64 --push --metadata-file "$tmp/build.json" \
  --label "org.opencontainers.image.revision=$revision" \
  -t "$repo:act8-$revision" nextjs-cv/api
digest=$(jq -er '."containerimage.digest" | select(test("^sha256:[0-9a-f]{64}$"))' "$tmp/build.json")
ref="$repo@$digest"
[[ $ref != "$old" ]] || { echo "Image déjà déployée" >&2; exit 1; }
cosign sign --timeout=10m --new-bundle-format=false --key "$keys/cosign.key" "$ref"
cosign verify --timeout=10m --new-bundle-format=false --key "$keys/cosign.pub" "$ref" >/dev/null
kubectl -n gitops-dev run check-api-candidate --restart=Never --image="$ref" --dry-run=server \
  --overrides='{"spec":{"automountServiceAccountToken":false,"imagePullSecrets":[{"name":"harbor-read"}]}}'
printf 'API actuelle : %s\nAPI candidate : %s\n' "$old" "$ref"
