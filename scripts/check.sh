#!/usr/bin/env bash
set -euo pipefail
for f in scripts/*.sh; do bash -n "$f"; done
for f in nextjs-cv/api/src/*.js release.config.cjs; do node --check "$f"; done
POSTGRES_PASSWORD=ci_test_only docker compose -f nextjs-cv/docker-compose.yml config -q
if git ls-files | grep -E '(^|/)node_modules/|\.(bak|swp)$'; then exit 1; fi
if bash scripts/verify.sh example.invalid/portfolio/api:latest; then exit 1; fi
echo "Static checks passed"
