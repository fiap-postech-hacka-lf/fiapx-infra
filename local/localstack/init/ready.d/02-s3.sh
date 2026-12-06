#!/bin/bash
# Bucket dos videos: CORS do frontend local, expiracao em 7 dias e aviso de upload na fila.
set -euo pipefail

BUCKET=fiapx-videos-000000000000

awslocal s3api head-bucket --bucket "$BUCKET" 2> /dev/null || awslocal s3api create-bucket --bucket "$BUCKET" > /dev/null

awslocal s3api put-bucket-cors --bucket "$BUCKET" --cors-configuration '{"CORSRules": [{
  "AllowedOrigins": ["http://localhost:5173"],
  "AllowedMethods": ["GET", "PUT", "POST", "HEAD"],
  "AllowedHeaders": ["*"],
  "ExposeHeaders": ["ETag"]
}]}'

awslocal s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration '{"Rules": [
  {"ID": "videos-7-dias", "Status": "Enabled", "Filter": {"Prefix": "videos/"}, "Expiration": {"Days": 7}},
  {"ID": "zips-7-dias", "Status": "Enabled", "Filter": {"Prefix": "zips/"}, "Expiration": {"Days": 7}}
]}'

url=$(awslocal sqs get-queue-url --queue-name fiapx-videos-uploads --query QueueUrl --output text)
arn=$(awslocal sqs get-queue-attributes --queue-url "$url" --attribute-names QueueArn \
  --query Attributes.QueueArn --output text)
notificacao=$(python3 -c 'import json, sys
print(json.dumps({"QueueConfigurations": [{
    "Id": "upload-de-video",
    "QueueArn": sys.argv[1],
    "Events": ["s3:ObjectCreated:*"],
    "Filter": {"Key": {"FilterRules": [{"Name": "prefix", "Value": "videos/"}]}},
}]}))' "$arn")
awslocal s3api put-bucket-notification-configuration --bucket "$BUCKET" --notification-configuration "$notificacao"
