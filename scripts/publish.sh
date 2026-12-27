#!/usr/bin/env bash
set -euo pipefail
: "${HARBOR_HOST:?}" "${GITHUB_SHA:?}" "${RUNNER_TEMP:?}"
mkdir -p reports
export BUILDX_METADATA_PROVENANCE=max
build_options=(--builder "${BUILDX_BUILDER:-harbor-builder}")
# The approved main job runs in the isolated guest. Its SSH proxy binds to loopback.
if [[ ${https_proxy:-} == http://127.0.0.1:3128 ]]; then
  build_options+=(--network host --allow network.host
    --build-arg "HTTPS_PROXY=$https_proxy" --build-arg "HTTP_PROXY=$https_proxy"
    --build-arg "https_proxy=$https_proxy" --build-arg "http_proxy=$https_proxy")
fi
for service in frontend api; do
  dir=nextjs-cv
  if [[ $service == api ]]; then dir+=/api; fi
  repo="$HARBOR_HOST/portfolio/$service"
  tag="$repo:sha-$GITHUB_SHA"
  meta="$RUNNER_TEMP/$service.json"
  docker buildx build "${build_options[@]}" --platform linux/amd64,linux/arm64 --provenance=mode=max \
    --metadata-file "$meta" --tag "$tag" --push "$dir"
  digest=$(jq -er '."containerimage.digest"' "$meta")
  ref="$repo@$digest"
  docker buildx imagetools inspect "$ref" | tee "reports/$service.inspect.txt"
  for arch in amd64 arm64; do
    trivy image --db-repository ghcr.io/aquasecurity/trivy-db:2 --timeout 15m --platform "linux/$arch" --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$ref" | tee "reports/$service-$arch.trivy.txt"
    syft "registry:$ref" --platform "linux/$arch" -o "spdx-json=reports/$service-$arch.spdx.json"
    jq -e '.spdxVersion and (.packages | length > 0)' "reports/$service-$arch.spdx.json" >/dev/null
  done
  # Refuse a fresh, unsigned test manifest. A registry/network error is not proof.
  testref="$HARBOR_HOST/portfolio/unsigned-test:$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT-$service"
  docker buildx imagetools create --annotation "index:org.opencontainers.image.revision=$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT-$service" -t "$testref" "$ref"
  # Buildx can print the full inspection even with --format. Only use the index header.
  unsigned=$(docker buildx imagetools inspect "$testref" | awk '/^Digest:/ {print $2}')
  if [[ ! $unsigned =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "Expected one SHA-256 index digest for $testref" >&2
    exit 1
  fi
  log="reports/$service-rejection.txt"
  if cosign verify --certificate-identity "https://github.com/$GITHUB_WORKFLOW_REF" --certificate-oidc-issuer https://token.actions.githubusercontent.com "$HARBOR_HOST/portfolio/unsigned-test@$unsigned" >"$log" 2>&1; then
    echo "Unsigned control accepted" >&2
    exit 1
  fi
  if ! grep -Ei 'no signatures found|no matching signatures|no signatures associated|no matching attestations' "$log"; then
    echo "Unexpected Cosign failure for $testref" >&2
    head -c 1500 "$log" >&2
    exit 1
  fi
  cosign sign --yes "$ref"
  jq -n --arg commit "$GITHUB_SHA" --arg run "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" \
    --arg url "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" --arg workflow "$GITHUB_WORKFLOW_REF" \
    '{builder:{id:$workflow},buildType:"https://github.com/docker/build-push-action",invocation:{configSource:{uri:$url,digest:{sha1:$commit},entryPoint:".github/workflows/release.yml"}},metadata:{buildInvocationId:$run},materials:[{uri:$url,digest:{sha1:$commit}}]}' > "$RUNNER_TEMP/index.json"
  cosign attest --yes --predicate "$RUNNER_TEMP/index.json" --type slsaprovenance "$ref"
  bash scripts/verify.sh "$ref" | tee "reports/$service.verify.txt"
  echo "$ref" > "reports/$service.ref"
done
