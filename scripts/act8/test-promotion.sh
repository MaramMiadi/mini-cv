#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
script=$(realpath "$(dirname "$0")/promote.sh")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir reports
git init -q -b main remote
git -C remote config core.autocrlf false
commit() {
  git -C remote add .
  git -C remote -c user.name=Test -c user.email=test@example.org commit -qm test
}
echo initial > remote/image
commit
git clone -q remote desired
git -C desired rev-parse HEAD > reports/dev.base
echo candidate > remote/image
commit
git -C remote rev-parse 'HEAD^{tree}' > reports/dev.tree
bash "$script" dev wait
test "$(cat reports/dev.published)" = "$(git -C remote rev-parse HEAD)"
echo 'OK exact commit'
cp reports/dev.published reports/dev.synced
cp reports/dev.published reports/staging.base
cp reports/dev.tree reports/staging.tree
bash "$script" staging wait
cmp reports/staging.published reports/dev.published
echo 'OK identical tree'
echo unexpected > remote/other
commit
if bash "$script" staging wait > log 2>&1; then exit 1; fi
grep -q 'différente' log
echo 'OK rejected unrelated change'
echo candidate2 > remote/image
commit
git -C remote rev-parse 'HEAD^{tree}' > reports/staging.tree
if bash "$script" staging wait > log 2>&1; then exit 1; fi
grep -q 'Historique inattendu' log
echo 'OK rejected unexpected parent'
cp reports/staging.published reports/staging.synced
echo mismatch > reports/k6.passed
if bash "$script" production prepare > log 2>&1; then exit 1; fi
grep -q 'differ' log
echo 'OK blocked production after mismatched k6'
