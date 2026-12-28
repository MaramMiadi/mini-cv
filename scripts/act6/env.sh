#!/usr/bin/env bash
# Use a disposable, dedicated AWS configuration directory for this shell.
export AWS_DEFAULT_REGION=us-east-1 AWS_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_PAGER=""
unset AWS_SESSION_TOKEN AWS_PROFILE AWS_DEFAULT_PROFILE
export AWS_CONFIG_FILE="$PWD/.act6/config" AWS_SHARED_CREDENTIALS_FILE="$PWD/.act6/credentials"
mkdir -p .act6 reports
chmod 700 .act6
export AWS_ENDPOINT_URL=http://127.0.0.1:4566
localaws() { aws --profile floci --endpoint-url "$AWS_ENDPOINT_URL" "$@"; }
aws configure set aws_access_key_id test --profile floci
aws configure set aws_secret_access_key test --profile floci
aws configure set region us-east-1 --profile floci
aws configure set s3.addressing_style path --profile floci
for i in {1..40}; do
  if localaws sts get-caller-identity >/dev/null 2>&1; then break; fi
  sleep 2
done
localaws sts get-caller-identity
