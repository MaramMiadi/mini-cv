#!/usr/bin/env bash
# Ubuntu lab only. Run as the operator, never from a Jenkins build.
set -euo pipefail
set +x
umask 077
account=portfolio-ci
home=/home/portfolio-ci
root=/var/lib/jenkins-agent/portfolio-lab
conf=/etc/portfolio-lab-agent
unit=portfolio-lab-agent.service
src=/var/lib/jenkins/.local/portfolio-act8/bin
url=http://127.0.0.1:8080
ca="$HOME/harbor-certs/ca.crt"
fail() { echo "$*" >&2; exit 1; }
prepare_workdir() {
  local parent=${root%/*}
  sudo test ! -L "$parent" && sudo test ! -L "$root" ||
    fail "Lien symbolique inattendu dans le chemin de travail"
  if ! sudo test -e "$parent"; then
    sudo install -d -o root -g "$account" -m 0710 "$parent"
  elif ! sudo -H -u "$account" test -x "$parent"; then
    sudo namei -l "$parent"
    case $(sudo stat -c '%U:%G:%a' "$parent") in
      root:root:700|root:portfolio-ci:700)
        sudo chgrp "$account" "$parent"
        sudo chmod g+x "$parent" ;;
      *) fail "Droits du parent inattendus, vérifier avant modification" ;;
    esac
  fi
  sudo install -d -o "$account" -g "$account" -m 0700 "$root"
  sudo namei -l "$root"
  sudo -H -u "$account" /bin/sh -ec 'cd "$1" && test -w . && test -r .' sh "$root" ||
    fail "Le compte de service ne peut pas utiliser son répertoire"
}
start_agent() {
  local invocation
  if ! sudo systemctl restart "$unit"; then
    sudo journalctl -u "$unit" -n 10 --no-pager
    return 1
  fi
  invocation=$(systemctl show "$unit" -p InvocationID --value)
  for i in {1..30}; do
    if sudo journalctl "_SYSTEMD_INVOCATION_ID=$invocation" --no-pager -o cat | grep -E 'INFO: Connected$' >/dev/null; then
      echo "portfolio-lab connecté"
      return 0
    fi
    sleep 1
  done
  fail "Connexion non confirmée. Vérifier le nœud dans Jenkins et le journal local de $unit."
}
[[ $(id -u) != 0 && -t 0 ]] || fail "Lancer depuis un terminal Ubuntu avec le compte opérateur."
if [[ ${1:-} == --repair-workdir ]]; then
  sudo test -f "$conf/managed" && sudo test -f "/etc/systemd/system/$unit" &&
    [[ $(getent passwd "$account" | cut -d: -f6,7) == "$home:/usr/sbin/nologin" ]] ||
    fail "Agent géré introuvable"
  prepare_workdir
  start_agent
  exit 0
fi
systemctl is-active --quiet jenkins || fail "Jenkins inactif"
getent group docker >/dev/null || fail "Groupe docker absent"
for tool in java curl git node npm docker jq cosign kubectl ssh-agent; do
  command -v "$tool" >/dev/null || fail "Outil manquant : $tool"
done
curl --noproxy '*' -fsS --max-time 10 --cacert "$ca" https://192.168.199.166:8443/api/v2.0/health |
  jq -e '.status=="healthy"' >/dev/null || fail "Vérifier Harbor et sa CA"
tmp=$(mktemp -d)
trap 'rm -f -- "$tmp/agent.jar" "$tmp/ca.pem" "$tmp/$unit" "$tmp/known_hosts"; rmdir "$tmp"' EXIT
curl --noproxy '*' -fsS --max-time 30 "$url/jnlpJars/agent.jar" -o "$tmp/agent.jar"
java -jar "$tmp/agent.jar" -version
cat /etc/ssl/certs/ca-certificates.crt "$ca" > "$tmp/ca.pem"
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' > "$tmp/known_hosts"
ssh-keygen -lf "$tmp/known_hosts" | grep -F 'SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU'
sudo -v
for f in crane gitleaks semgrep semgrep.id syft trivy yq; do
  sudo test -s "$src/$f" || fail "Outil absent : $src/$f"
done
if id "$account" >/dev/null 2>&1; then
  [[ $(getent passwd "$account" | cut -d: -f6,7) == "$home:/usr/sbin/nologin" ]] &&
    sudo test -f "$conf/managed" || fail "Compte préexistant non géré"
else
  [[ ! -e $home && ! -e $root && ! -e $conf && ! -e /etc/systemd/system/$unit ]] || fail "Chemin déjà utilisé"
  sudo install -d -m 0755 "$conf"
  sudo touch "$conf/managed"
  sudo useradd --system --create-home --user-group --home-dir "$home" --shell /usr/sbin/nologin "$account"
fi
prepare_workdir
sudo install -m 0644 "$tmp/agent.jar" "$tmp/ca.pem" "$tmp/known_hosts" "$conf/"
sudo install -d -m 0755 "$conf/bin"
for f in crane gitleaks semgrep syft trivy yq; do
  sudo install -m 0755 "$src/$f" "$conf/bin/$f"
done
sudo install -m 0644 "$src/semgrep.id" "$conf/bin/"
sudo -H -u "$account" env PATH="$conf/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin" bash -ec '
  node --version
  kubectl version --client
  crane version
  yq --version
  command -v cosign
'
cat > "$tmp/$unit" <<'UNIT'
[Unit]
Description=Jenkins portfolio-lab
After=jenkins.service docker.service network-online.target
Wants=jenkins.service docker.service network-online.target

[Service]
User=portfolio-ci
Group=portfolio-ci
SupplementaryGroups=docker
WorkingDirectory=/var/lib/jenkins-agent/portfolio-lab
Environment=HOME=/home/portfolio-ci
Environment=PATH=/etc/portfolio-lab-agent/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin
Environment=SSL_CERT_FILE=/etc/portfolio-lab-agent/ca.pem
Environment="GIT_SSH_COMMAND=ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/etc/portfolio-lab-agent/known_hosts"
LoadCredential=agent-secret:/etc/portfolio-lab-agent/secret
ExecStartPre=/usr/bin/docker version --format={{.Server.Version}}
ExecStart=/usr/bin/java -Xmx256m -jar /etc/portfolio-lab-agent/agent.jar -url http://127.0.0.1:8080/ -name portfolio-lab -secret @%d/agent-secret -webSocket -workDir /var/lib/jenkins-agent/portfolio-lab
Restart=always
RestartSec=15
UMask=0022

[Install]
WantedBy=multi-user.target
UNIT
sudo systemd-analyze verify "$tmp/$unit"
if ! sudo test -s "$conf/secret" || [[ ${1:-} == --renew ]]; then
  read -rs -p 'Secret du nœud portfolio-lab (saisie masquée) : ' secret
  echo
  [[ $secret =~ ^[a-fA-F0-9]{64}$ ]] || fail "Format de secret inattendu"
  sudo -v
  printf '%s' "$secret" | sudo -n sh -c 'umask 077; cat > /etc/portfolio-lab-agent/secret'
  unset secret
fi
sudo install -m 0644 "$tmp/$unit" "/etc/systemd/system/$unit"
sudo systemctl daemon-reload
sudo systemctl enable "$unit"
start_agent
