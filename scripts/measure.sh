#!/usr/bin/env bash
set -euo pipefail
baseline=c20a8576f140f8f2accb95e665261c1e99824aad
git cat-file -e "$baseline^{commit}"
mkdir -p reports
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git archive "$baseline" nextjs-cv | tar -x -C "$tmp"
printf 'before=%s\nafter=%s\n' "$baseline" "$(git rev-parse HEAD)" > reports/revisions.txt
docker buildx version >> reports/revisions.txt
trivy_image=aquasec/trivy:0.58.2
docker pull "$trivy_image"
cache="$tmp/trivy"
mkdir -p "$cache"
docker run --rm --user "$(id -u):$(id -g)" -e TRIVY_CACHE_DIR=/cache -v "$cache:/cache" "$trivy_image" image --download-db-only
echo 'service,version,bytes,seconds,total,high_critical' > reports/images.csv
for service in frontend api; do
  dir=nextjs-cv
  if [[ $service == api ]]; then dir+=/api; fi
  for version in before after; do
    context=$dir
    if [[ $version == before ]]; then context=$tmp/$dir; fi
    tag=mini-cv-$service:$version
    start=$(date +%s)
    docker buildx build --no-cache --load --platform linux/amd64 -t "$tag" "$context"
    duration=$(($(date +%s)-start))
    size=$(docker image inspect --format '{{.Size}}' "$tag")
    docker image save "$tag" > "$tmp/image.tar"
    report="reports/$service-$version.json"
    docker run --rm --user "$(id -u):$(id -g)" -e TRIVY_CACHE_DIR=/cache -v "$cache:/cache" -v "$tmp/image.tar:/image.tar:ro" "$trivy_image" \
      image --skip-db-update --input /image.tar --scanners vuln --format json > "$report"
    counts=$(jq -er '[.Results[]?.Vulnerabilities[]?] | [length, (map(select(.Severity=="HIGH" or .Severity=="CRITICAL"))|length)] | @csv' "$report")
    echo "$service,$version,$size,$duration,$counts" | tee -a reports/images.csv
    if [[ $version == after ]]; then
      docker run --rm -v "$tmp/image.tar:/image.tar:ro" anchore/syft:v1.20.0 docker-archive:/image.tar -o spdx-json > "reports/$service.spdx.json"
      jq -e '.spdxVersion and (.packages|length>0)' "reports/$service.spdx.json" >/dev/null
    fi
  done
done
node scripts/image-table.cjs reports/images.csv | tee reports/comparison.md
if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then cat reports/comparison.md >> "$GITHUB_STEP_SUMMARY"; fi
