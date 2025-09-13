#!/usr/bin/env bash
# iam_auth_setup.sh
# Usage: ./iam_auth_setup.sh
# Prereqs: docker, docker-compose, aws-cli, jq

set -euo pipefail
IFS=$'\n\t'

# Config
LOCALSTACK_EDGE_URL="http://localhost:4566"
OPENAPI_FILE="api-proxy-openapi.yaml"
STACK_SERVICE_NAME="localstack"
API_STAGE="dev"
REGION="us-east-1"
MAX_WAIT_SECONDS=60

function echo_err() { echo -e "\033[1;31m[ERROR]\033[0m $*" >&2; }
function echo_ok()  { echo -e "\033[1;32m[OK]\033[0m $*"; }
function echo_info(){ echo -e "\033[1;34m[INFO]\033[0m $*"; }

# 1) Start LocalStack (docker compose up -d)
echo_info "Starting LocalStack Docker container..."
if [ -f docker-compose.yml ] || [ -f docker-compose.yaml ]; then
  if command -v docker-compose >/dev/null 2>&1; then
    docker-compose up -d
  else
    docker compose up -d
  fi
else
  echo_err "No docker-compose.yml found in current directory. Please add one (see LocalStack doc). Exiting."
  exit 1
fi
echo_ok "Docker compose started."

# 2) Wait for LocalStack to be ready
echo_info "Waiting for LocalStack to start..."
sleep 10

# 3) Check if LocalStack is ready
echo_info "Checking LocalStack health..."
if curl -sSf "${LOCALSTACK_EDGE_URL}/_localstack/health" >/dev/null 2>&1; then
  echo_ok "LocalStack is ready."
else
  echo_err "LocalStack is not ready. Please check docker logs."
  exit 2
fi

# 4) Create IAM User for API access
echo_info "Creating IAM User for API access..."
USER_NAME="api-user"
aws --endpoint-url="${LOCALSTACK_EDGE_URL}" iam create-user \
  --user-name "${USER_NAME}" \
  --region "${REGION}" >/dev/null

echo_ok "IAM User created: ${USER_NAME}"

# 5) Create Access Key for the user
echo_info "Creating Access Key for API user..."
ACCESS_KEY_RESULT="access-key.json"
aws --endpoint-url="${LOCALSTACK_EDGE_URL}" iam create-access-key \
  --user-name "${USER_NAME}" \
  --region "${REGION}" \
  > "${ACCESS_KEY_RESULT}"

ACCESS_KEY_ID=$(jq -r '.AccessKey.AccessKeyId' "${ACCESS_KEY_RESULT}")
SECRET_ACCESS_KEY=$(jq -r '.AccessKey.SecretAccessKey' "${ACCESS_KEY_RESULT}")

echo_ok "Access Key created: ${ACCESS_KEY_ID}"

# 6) Create IAM Policy for API access
echo_info "Creating IAM Policy for API access..."
POLICY_NAME="APIUserPolicy"
POLICY_DOCUMENT='{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "execute-api:Invoke"
      ],
      "Resource": "arn:aws:execute-api:*:*:*"
    }
  ]
}'

aws --endpoint-url="${LOCALSTACK_EDGE_URL}" iam create-policy \
  --policy-name "${POLICY_NAME}" \
  --policy-document "${POLICY_DOCUMENT}" \
  --region "${REGION}" >/dev/null

echo_ok "IAM Policy created: ${POLICY_NAME}"

# 7) Attach policy to user
echo_info "Attaching policy to user..."
aws --endpoint-url="${LOCALSTACK_EDGE_URL}" iam attach-user-policy \
  --user-name "${USER_NAME}" \
  --policy-arn "arn:aws:iam::000000000000:policy/${POLICY_NAME}" \
  --region "${REGION}" >/dev/null

echo_ok "Policy attached to user."

# 8) Import OpenAPI into API Gateway
IMPORT_RESULT="import-result.json"
echo_info "Importing OpenAPI file '${OPENAPI_FILE}' into LocalStack API Gateway..."
aws --endpoint-url="${LOCALSTACK_EDGE_URL}" apigateway import-rest-api \
  --body "fileb://${OPENAPI_FILE}" \
  --parameters endpointConfigurationTypes=REGIONAL \
  --region "${REGION}" \
  > "${IMPORT_RESULT}"

if [ ! -s "${IMPORT_RESULT}" ]; then
  echo_err "Import appeared to fail (empty ${IMPORT_RESULT}). Check docker logs and LocalStack status."
  exit 5
fi

API_ID=$(jq -r '.id // empty' "${IMPORT_RESULT}")
if [ -z "${API_ID}" ]; then
  echo_err "Failed to extract API id from ${IMPORT_RESULT}. Contents:"
  cat "${IMPORT_RESULT}"
  exit 6
fi
echo_ok "Imported API. ID = ${API_ID}"

# 9) Create a deployment (stage)
DEPLOYMENT_OUTPUT="deployment.json"
echo_info "Creating deployment and stage '${API_STAGE}'..."
aws --endpoint-url="${LOCALSTACK_EDGE_URL}" apigateway create-deployment \
  --rest-api-id "${API_ID}" \
  --stage-name "${API_STAGE}" \
  --region "${REGION}" \
  > "${DEPLOYMENT_OUTPUT}"

if [ ! -s "${DEPLOYMENT_OUTPUT}" ]; then
  echo_err "Deployment appears to have failed (empty ${DEPLOYMENT_OUTPUT}). Check LocalStack logs."
  exit 7
fi
echo_ok "Deployment created (stage: ${API_STAGE})."

# 10) Save configuration
CONFIG_FILE="iam-auth-config.json"
cat > "${CONFIG_FILE}" << EOF
{
  "userName": "${USER_NAME}",
  "accessKeyId": "${ACCESS_KEY_ID}",
  "secretAccessKey": "${SECRET_ACCESS_KEY}",
  "policyName": "${POLICY_NAME}",
  "region": "${REGION}",
  "apiGateway": {
    "apiId": "${API_ID}",
    "stage": "${API_STAGE}",
    "baseUrl": "${LOCALSTACK_EDGE_URL}/restapis/${API_ID}/${API_STAGE}/_user_request_"
  }
}
EOF

echo_ok "Configuration saved to ${CONFIG_FILE}"

# 11) Print the LocalStack API endpoint(s)
BASE_INVOKE_URL="${LOCALSTACK_EDGE_URL}/restapis/${API_ID}/${API_STAGE}/_user_request_"
echo_ok "Your LocalStack API Gateway with IAM authentication is ready:"
echo
echo "  GET  -> ${BASE_INVOKE_URL}/hello"
echo "  POST -> ${BASE_INVOKE_URL}/echo"
echo "  GET  -> ${BASE_INVOKE_URL}/users/123"
echo
echo_info "IAM Authentication Details:"
echo "  User: ${USER_NAME}"
echo "  Access Key ID: ${ACCESS_KEY_ID}"
echo "  Secret Access Key: ${SECRET_ACCESS_KEY}"
echo
echo_info "To use AWS credentials in API calls:"
echo "  export AWS_ACCESS_KEY_ID=${ACCESS_KEY_ID}"
echo "  export AWS_SECRET_ACCESS_KEY=${SECRET_ACCESS_KEY}"
echo "  aws --endpoint-url=${LOCALSTACK_EDGE_URL} apigateway get-rest-api --rest-api-id ${API_ID} --region ${REGION}"

# 12) Quick smoke tests
read -r -p "Do you want the script to run quick curl tests against the new gateway endpoints now? (y/N) " RUN_SMOKE
if [[ "${RUN_SMOKE}" =~ ^[Yy]$ ]]; then
  echo_info "Running GET /hello..."
  curl -sS "${BASE_INVOKE_URL}/hello" || echo_err "GET /hello failed."
  echo -e "\n"
  echo_info "Running POST /echo..."
  curl -sS -X POST -H "Content-Type: application/json" \
    -d '{"msg":"hello gateway"}' "${BASE_INVOKE_URL}/echo" || echo_err "POST /echo failed."
  echo -e "\n"
  echo_info "Running GET /users/123..."
  curl -sS "${BASE_INVOKE_URL}/users/123" || echo_err "GET /users/123 failed."
  echo -e "\n"
  echo_ok "Smoke tests finished."
else
  echo_info "Skipping smoke tests. Use the endpoints above to test manually."
fi

echo
echo_ok "IAM Authentication setup completed successfully!"
echo
echo_info "Note: This setup uses IAM instead of Cognito because LocalStack's Cognito support is limited."
echo_info "For production use, consider using AWS Cognito directly or a different authentication method."
echo
echo_ok "Script completed successfully."
