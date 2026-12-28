#!/usr/bin/env bash
set -euo pipefail
source scripts/act6/env.sh
export TF_IN_AUTOMATION=1
tool=${1:-terraform}
envname=${2:-dev}
case "$tool" in terraform|tofu) ;; *) exit 2;; esac
case "$envname" in dev|staging|prod) ;; *) exit 2;; esac
bucket=portfolio-tf-state
key="$tool/$envname/terraform.tfstate"
localaws s3api head-bucket --bucket "$bucket" 2>/dev/null || localaws s3 mb "s3://$bucket"
localaws s3api put-bucket-versioning --bucket "$bucket" --versioning-configuration Status=Enabled
export TF_DATA_DIR="$PWD/.act6/$tool-$envname"
tf() { "$tool" -chdir=infra "$@"; }
# Dedicated disposable environment. Refuse to adopt pre-existing resources.
name="portfolio-$envname"
if localaws s3api head-bucket --bucket "$name" 2>/dev/null; then
  echo "Existing $name bucket; use a fresh Floci instance" >&2; exit 1
fi
tf version
tf init -no-color -reconfigure -backend-config="key=$key"
tf fmt -recursive
tf validate -no-color
tf plan -no-color -var-file="$envname.tfvars" -out=run.tfplan
tf apply -no-color run.tfplan
localaws s3api head-object --bucket "$bucket" --key "$key" --query ContentLength
localaws s3api list-buckets --query "Buckets[?Name=='$name'].Name" | jq -e --arg name "$name" 'select(.==[$name])'
localaws sqs get-queue-url --queue-name "$name"
localaws dynamodb describe-table --table-name "$name" --query 'Table.[TableName,TableStatus]'
if [[ "$tool" == terraform ]]; then
  tf apply -no-color -var-file="$envname.tfvars" -var=hold_lock=true -auto-approve >reports/holder.log 2>&1 &
  pid=$!
  for i in {1..45}; do
    grep -q 'sleep 35' reports/holder.log && break
    kill -0 "$pid" 2>/dev/null || { cat reports/holder.log; exit 1; }
    sleep 1
  done
  localaws s3api head-object --bucket "$bucket" --key "$key.tflock" --query ContentLength
  echo "Q128 terraform plan -lock-timeout=0s" >reports/lock.log
  if tf plan -no-color -lock-timeout=0s -var-file="$envname.tfvars" >>reports/lock.log 2>&1; then
    wait "$pid"; echo "Concurrent plan unexpectedly succeeded"; exit 1
  fi
  cat reports/lock.log
  grep -qi 'Error acquiring the state lock' reports/lock.log
  wait "$pid" || { cat reports/holder.log; exit 1; }
fi
tf destroy -no-color -var-file="$envname.tfvars" -auto-approve
test -z "$(tf state list)"
echo "State empty: $key"
