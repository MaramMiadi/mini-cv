#!/usr/bin/env bash
set -euo pipefail
cd nextjs-cv/api
export POSTGRES_PASSWORD=$(openssl rand -hex 24)
id=$(docker run -d --rm -p 127.0.0.1::5432 -e POSTGRES_PASSWORD postgres:16-alpine)
trap 'docker stop "$id" >/dev/null' EXIT
port=$(docker port "$id" 5432/tcp | cut -d: -f2)
export DATABASE_URL="postgresql://postgres:$POSTGRES_PASSWORD@127.0.0.1:$port/postgres"
npm ci
npx prisma generate
npx prisma migrate deploy
NODE_ENV=test npm test
npm audit --audit-level=high
