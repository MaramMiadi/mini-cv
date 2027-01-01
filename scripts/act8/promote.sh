#!/usr/bin/env bash
set -euo pipefail
env=$1
phase=${2:?prepare, wait or verify}
case "$env" in
  dev) if [[ $phase == prepare ]]; then
    git clone --single-branch -b main "${GITOPS_URL:?}" desired
  fi ;;
  staging) test -s reports/dev.synced ;;
  production) cmp reports/staging.synced reports/k6.passed ;;
  *) exit 2 ;;
esac
file="overlays/$env/kustomization.yaml"
case "$phase" in
prepare)
test -z "$(git -C desired status --porcelain)"
git -C desired rev-parse HEAD > "reports/$env.base"
for app in api frontend; do
  digest=$(cat "reports/$app.digest")
  [[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
  APP=$app DIGEST=$digest yq -i '(.images[] | select(.name == ("docker.io/portfolio/" + strenv(APP)))) |= (del(.newTag) | .digest = strenv(DIGEST))' "desired/$file"
done
kubectl kustomize "desired/overlays/$env" > "reports/$env.yaml"
for app in api frontend; do
  grep -F "image: 192.168.199.166:8443/portfolio/$app@$(cat reports/$app.digest)" "reports/$env.yaml"
done
git -C desired add "$file"
git -C desired diff --cached --binary -- "$file" > "reports/$env.patch"
git -C desired write-tree > "reports/$env.tree"
git -C desired restore --source=HEAD --staged --worktree -- "$file"
;;
wait)
base=$(cat "reports/$env.base")
tree=$(cat "reports/$env.tree")
echo "Publication attendue : $env depuis $base"
for i in {1..60}; do
  if ! timeout 20 git -C desired fetch -q origin main; then sleep 8; continue; fi
  head=$(git -C desired rev-parse FETCH_HEAD)
  if [[ $head != "$base" && $(git -C desired show -s --format=%P "$head") != "$base" ]]; then
    echo "Historique inattendu sur main" >&2; exit 1
  fi
  if [[ $(git -C desired rev-parse "$head^{tree}") == "$tree" ]]; then
    git -C desired merge --ff-only "$head"
    echo "$head" > "reports/$env.published"
    exit 0
  fi
  [[ $head == "$base" ]] || { echo "Modification différente du rendu attendu" >&2; exit 1; }
  sleep 8
done
echo "Publication non reçue pour $env" >&2; exit 1
;;
verify)
revision=$(git -C desired rev-parse HEAD)
[[ $revision == "$(cat "reports/$env.published")" ]]
;;
*) exit 2 ;;
esac
[[ $phase == verify ]] || exit 0
for i in {1..100}; do
  state=$(kubectl -n argocd get application "portfolio-$env" -o json)
  summary=$(jq -r '.status | [.sync.revision,.sync.status,.health.status,.operationState.phase,([.conditions[]?.type]|join(","))] | @tsv' <<< "$state")
  if [[ $summary != "${previous:-}" ]]; then
    echo "portfolio-$env $summary"
    jq -r '.status.resources[]? | select(.status=="OutOfSync") | [.kind,.name,.status] | @tsv' <<< "$state"
    previous=$summary
  fi
  if jq -e --arg rev "$revision" '.status.sync.revision==$rev and .status.sync.status=="Synced" and .status.health.status=="Healthy"' <<< "$state" >/dev/null; then
    jq -e '.status | {revision:.sync.revision,sync:.sync.status,health:.health.status,migrations:[.operationState.syncResult.resources[]? | select(.kind=="Job" and .name=="migrate") | {name,hookPhase,syncPhase}]}' <<< "$state" > "reports/$env.status.json"
    for app in api frontend; do
      kubectl -n "gitops-$env" rollout status deployment/"$app" --timeout=3m
      image=$(kubectl -n "gitops-$env" get deploy "$app" -o jsonpath='{.spec.template.spec.containers[0].image}')
      [[ $image == "192.168.199.166:8443/portfolio/$app@$(cat reports/$app.digest)" ]]
      echo "$image"
    done
    echo "$revision" > "reports/$env.synced"
    exit 0
  fi
  sleep 6
done
echo "Délai dépassé pour portfolio-$env à la révision $revision" >&2
exit 1
