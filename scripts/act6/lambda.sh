#!/usr/bin/env bash
set -euo pipefail
source scripts/act6/env.sh
name="hello-$(date +%s)-$$"
zip -jq .act6/function.zip scripts/act6/index.js
localaws lambda create-function --function-name "$name" --runtime nodejs22.x --role arn:aws:iam::000000000000:role/lambda --handler index.handler --timeout 20 --zip-file fileb://.act6/function.zip --query FunctionArn
localaws lambda wait function-active-v2 --function-name "$name"
localaws lambda invoke --function-name "$name" --cli-read-timeout 180 .act6/response.json
jq -e 'select(.statusCode==200 and .body=="Bonjour Floci")' .act6/response.json
