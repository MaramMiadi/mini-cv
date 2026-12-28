#!/usr/bin/env bash
set -euo pipefail
source scripts/act6/env.sh
name="portfolio-demo-$(date +%s)-$$"
echo "Q108-109 S3"
localaws s3 mb "s3://$name"
echo "Portfolio Activity 6" > .act6/source.txt
localaws s3 cp .act6/source.txt "s3://$name/contact.txt"
localaws s3 cp "s3://$name/contact.txt" .act6/copy.txt
cmp .act6/{source,copy}.txt
sha256sum .act6/{source,copy}.txt
echo "Q110 SQS"
q=$(localaws sqs create-queue --queue-name "$name" --query QueueUrl --output text)
localaws sqs send-message --queue-url "$q" --message-body "Bonjour Floci"
body=$(localaws sqs receive-message --queue-url "$q" --wait-time-seconds 5 --query 'Messages[0].Body' --output text)
echo "$body"
test "$body" = 'Bonjour Floci'
echo "Q111 DynamoDB"
localaws dynamodb create-table --table-name "$name" --attribute-definitions AttributeName=id,AttributeType=S --key-schema AttributeName=id,KeyType=HASH --billing-mode PAY_PER_REQUEST --query TableDescription.TableName
localaws dynamodb wait table-exists --table-name "$name"
for skill in Docker Terraform Ansible; do
  localaws dynamodb put-item --table-name "$name" --item "{\"id\":{\"S\":\"$skill\"}}"
done
localaws dynamodb scan --consistent-read --table-name "$name" | jq -e '[.Items[].id.S]|sort|select(.==["Ansible","Docker","Terraform"])'
echo "Q113 Secrets Manager"
localaws secretsmanager create-secret --name "$name" --secret-string demo-local --query Name
test "$(localaws secretsmanager get-secret-value --secret-id "$name" --query SecretString --output text)" = demo-local
echo "Lecture vérifiée sans afficher la valeur"
