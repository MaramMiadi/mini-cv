#!/usr/bin/env bash
# Disposable registry and test key on an ephemeral GitHub runner only.
set -euo pipefail
case "$1" in
  api) context=nextjs-cv/api ;;
  frontend) context=nextjs-cv ;;
  *) exit 2 ;;
esac
mkdir -p reports
keydir=$(mktemp -d)
trap 'rm -rf "$keydir"' EXIT
docker run -d --name lab-registry -p 127.0.0.1:5000:5000 registry:2
curl -fsS --retry 10 --retry-connrefused http://localhost:5000/v2/
repo="localhost:5000/portfolio/$1"
docker buildx build --platform linux/amd64,linux/arm64 --push --provenance=mode=max \
  --metadata-file reports/build.json -t "$repo:$GITHUB_SHA" "$context"
digest=$(jq -er '."containerimage.digest"' reports/build.json)
image="$repo@$digest"
docker buildx imagetools inspect "$image" | tee reports/inspect.txt
docker buildx imagetools inspect "$image" --raw > reports/index.json
for arch in amd64 arm64; do
  jq -e --arg a "$arch" 'any(.manifests[]; .platform.os=="linux" and .platform.architecture==$a)' reports/index.json
done
docker buildx imagetools inspect "$image" --format '{{json .Provenance}}' > reports/provenance.json
jq -e 'type=="object" and length>0' reports/provenance.json
export COSIGN_PASSWORD
COSIGN_PASSWORD=$(openssl rand -hex 24)
cosign_lab() {
  docker run --rm --network host --user "$(id -u):$(id -g)" -e HOME=/tmp -e COSIGN_PASSWORD \
    -v "$keydir:/keys" -w /keys gcr.io/projectsigstore/cosign:v2.4.3 "$@"
}
cosign_lab generate-key-pair
cp "$keydir/cosign.pub" reports/
verify_lab() {
  cosign_lab verify --key cosign.pub --insecure-ignore-tlog=true "$image"
}
# This local test uses no public transparency log. Production uses keyless OIDC.
if verify_lab >reports/unsigned.txt 2>&1; then
  echo "Unexpected signature on a fresh image" >&2
  exit 1
fi
grep -Ei 'no signatures found|no matching signatures|no signatures associated' reports/unsigned.txt
cosign_lab sign --yes --key cosign.key --tlog-upload=false "$image"
verify_lab > reports/verified.json
jq -e --arg d "$digest" 'any(.[]; .critical.image["docker-manifest-digest"]==$d)' reports/verified.json
echo "$image rejected before signing and verified after signing" >> "$GITHUB_STEP_SUMMARY"

# Bind the original BuildKit predicate and a separate SPDX inventory to each
# platform manifest. No registry password or test private key leaves the job.
for arch in amd64 arm64; do
  base="$1-$arch"
  child=$(jq -er --arg a "$arch" '[.manifests[] | select(.platform.os=="linux" and .platform.architecture==$a)] | select(length==1) | .[0].digest' reports/index.json)
  [[ "$child" =~ ^sha256:[a-f0-9]{64}$ ]]
  docker run --rm --network host -e SYFT_REGISTRY_INSECURE_USE_HTTP=true \
    anchore/syft:v1.20.0 "registry:$repo@$child" -o spdx-json > "reports/$base.spdx.json"
  count=$(jq -er '.packages | length | select(.>0)' "reports/$base.spdx.json")
  statement="$base.intoto.json"
  jq -e --arg platform "linux/$arch" --arg repo "$repo" --arg sha "${child#sha256:}" --arg rev "$GITHUB_SHA" '
    .[$platform].SLSA | select(.buildDefinition and .runDetails and (tostring | contains($rev))) |
    {_type:"https://in-toto.io/Statement/v1", subject:[{name:$repo,digest:{sha256:$sha}}],
     predicateType:"https://slsa.dev/provenance/v1",predicate:.}' reports/provenance.json > "$keydir/$statement"
  cosign_lab sign-blob --yes --key cosign.key --tlog-upload=false "$statement" > "reports/$statement.sig"
  cp "$keydir/$statement" reports/
  base64 -d "reports/$statement.sig" > "$keydir/signature"
  verify_statement() {
    openssl dgst -sha256 -verify reports/cosign.pub -signature "$keydir/signature" "$1"
  }
  verify_statement "reports/$statement"
  jq '.subject[0].digest.sha256=("0"*64)' "reports/$statement" > "$keydir/changed.json"
  if verify_statement "$keydir/changed.json" > "reports/$base-negative.txt" 2>&1; then
    echo "Modified statement accepted" >&2
    exit 1
  fi
  grep -qi 'verification failure' "reports/$base-negative.txt"
  echo "$base • $child • $count SPDX packages • signature verified • modified subject rejected" >> "$GITHUB_STEP_SUMMARY"
done
(cd reports && sha256sum *.spdx.json *.intoto.json *.sig cosign.pub > SHA256SUMS && sha256sum -c SHA256SUMS)
