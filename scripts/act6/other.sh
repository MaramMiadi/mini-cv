#!/usr/bin/env bash
set -euo pipefail
source scripts/act6/env.sh
case "${1:-}" in
  terragrunt)
    localaws s3 mb s3://portfolio-tf-state
    export TG_TF_PATH="$(command -v terraform)" TG_NON_INTERACTIVE=true
    cd infra
    for LAB_ENV in dev staging prod; do
      export LAB_ENV
      terragrunt run -- init -no-color
      terragrunt run -- plan -no-color
    done
    ;;
  pulumi)
    export PULUMI_CONFIG_PASSPHRASE=local-demo PULUMI_HOME="$PWD/.act6/pulumi"
    mkdir -p "$PULUMI_HOME"
    pulumi login "file://$PULUMI_HOME"
    cd pulumi
    pulumi stack select dev --create
    pulumi up --yes --skip-preview
    localaws sqs get-queue-url --queue-name pulumi-demo
    pulumi destroy --yes --skip-preview
    ;;
  *) exit 2 ;;
esac
