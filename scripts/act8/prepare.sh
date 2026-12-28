prepare() {
  kubectl create ns "$1" --dry-run=client -o yaml | kubectl apply -f -
  if ! kubectl -n "$1" get secret db-credentials >/dev/null 2>&1; then
    openssl rand -hex 24 | tr -d '\n' | kubectl -n "$1" create secret generic db-credentials --from-file=password=/dev/stdin
  fi
}
