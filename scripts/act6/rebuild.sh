#!/usr/bin/env bash
set -euo pipefail
tf() { terraform -chdir=infra/server "$@"; }
deploy() {
  tf apply -no-color -auto-approve
  ansible-playbook -i localhost, ansible/act6.yml -e "server_name=$(tf output -raw server_name)"
  curl -fsS http://127.0.0.1:18086/
  echo
}
remove() {
  tf destroy -no-color -auto-approve
  test -z "$(tf state list)"
  ! docker inspect portfolio-act6-web >/dev/null 2>&1 || exit 1
}
tf init -no-color
case "${1:-cycle}" in
  up) deploy ;;
  down) remove ;;
  cycle)
    deploy
    remove
    start=$(date +%s%3N)
    deploy
    echo "Reconstruction Docker + Ansible + HTTP: $(($(date +%s%3N)-start)) ms"
    remove ;;
  *) exit 2 ;;
esac
