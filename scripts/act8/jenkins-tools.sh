#!/usr/bin/env bash
# Run on the Linux agent as its service user, outside the checkout.
set -euo pipefail
[[ $(uname -sm) == 'Linux x86_64' && $(id -u) != 0 && -w $HOME ]] ||
  { echo "Compte non root avec HOME accessible requis sur Linux x86_64" >&2; exit 1; }
umask 022
bin="$HOME/.local/portfolio-act8/bin"
mkdir -p "$bin"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fetch_tool() {
  local name=$1 release=$2 sha=$3
  echo "Installation de $name"
  curl --fail --progress-bar --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 2 --connect-timeout 12 --max-time 180 "https://github.com/$release" -o "$tmp/download"
  printf '%s  %s\n' "$sha" "$tmp/download" | sha256sum --check -
  if [[ $name == yq ]]; then
    cp "$tmp/download" "$tmp/$name"
  else
    local member
    member=$(tar -tzf "$tmp/download" | grep -Ex "(\./)?$name")
    tar -xOzf "$tmp/download" "$member" > "$tmp/$name"
    test -s "$tmp/$name"
  fi
  install -m 0755 "$tmp/$name" "$bin/$name"
}
fetch_tool gitleaks gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
fetch_tool trivy aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6
fetch_tool syft anchore/syft/releases/download/v1.58.0/syft_1.58.0_linux_amd64.tar.gz 8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8
fetch_tool crane google/go-containerregistry/releases/download/v0.22.1/go-containerregistry_Linux_x86_64.tar.gz 0ab7a1d6932a213aed964ce97666c3077fe691c8606413674a8b3e0b9ec4cda0
fetch_tool yq mikefarah/yq/releases/download/v4.55.1/yq_linux_amd64 6e92be74575f4a03255b0aff9f7fcba37071a26c955387d4f62ca21ed4e190e9
# Pin the local Semgrep image by ID. Never mount the Docker socket or Jenkins home.
image=$(docker image inspect --format '{{.Id}}' semgrep/semgrep:latest)
[[ $image =~ ^sha256:[0-9a-f]{64}$ ]]
printf '%s\n' "$image" > "$bin/semgrep.id"
cat > "$bin/semgrep" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
image=$(cat "$(dirname "$0")/semgrep.id")
args=()
if [[ ${1:-} != --version ]]; then
  [[ -d nextjs-cv && -f delivery/Jenkinsfile ]] || exit 2
  args=(-v "$PWD/nextjs-cv:/src/nextjs-cv:ro")
fi
exec docker run --rm --pull=never --user "$(id -u):$(id -g)" -e HOME=/tmp -w /src \
  "${args[@]}" --entrypoint semgrep "$image" "$@"
WRAPPER
chmod 0755 "$bin/semgrep"
export PATH="$bin:$PATH:/snap/bin"
gitleaks version
semgrep --version
trivy --version
syft version
crane version
yq --version
node --version
npm --version
kubectl version --client
cosign version
echo "Outils disponibles dans $bin"
