#!/usr/bin/env bash
# simple_api_setup.sh
# Usage: ./simple_api_setup.sh
# Prereqs: docker, docker-compose, aws-cli, jq

set -euo pipefail
IFS=$'\n\t'

# Config
LOCALSTACK_EDGE_URL="http://localhost:4566"
OPENAPI_FILE="api-proxy-openapi.yaml"
API_STAGE="dev"
REGION="us-east-1"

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

# 2) Wait a bit for LocalStack to start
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

# 4) Validate prerequisites: aws, jq, openapi file present
for cmd in aws jq curl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo_err "Required command '$cmd' not found in PATH. Install it and re-run the script."
    exit 3
  fi
done

if [ ! -f "$OPENAPI_FILE" ]; then
  echo_err "OpenAPI file '${OPENAPI_FILE}' not found in current directory. Place your file and re-run."
  exit 4
fi

# 5) Import OpenAPI into API Gateway (LocalStack)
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

# 6) Create a deployment (stage)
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

# 7) Print the LocalStack API endpoint(s)
BASE_INVOKE_URL="${LOCALSTACK_EDGE_URL}/restapis/${API_ID}/${API_STAGE}/_user_request_"
echo_ok "Your LocalStack API Gateway endpoints are ready:"
echo
echo "  GET  -> ${BASE_INVOKE_URL}/hello"
echo "  POST -> ${BASE_INVOKE_URL}/echo"
echo "  GET  -> ${BASE_INVOKE_URL}/users/123"
echo
echo_info "Note: replace paths above with your API paths as defined in ${OPENAPI_FILE}."

# 8) Quick smoke tests
read -r -p "Do you want the script to run quick curl tests against the new gateway endpoints now? (y/N) " RUN_SMOKE
if [[ "${RUN_SMOKE}" =~ ^[Yy]$ ]]; then
  echo_info "Running GET /hello..."
  curl -sS "${BASE_INVOKE_URL}/hello" || echo_err "GET /hello failed. Ensure your Node app is running on port 3000 and reachable via host.docker.internal."
  echo -e "\n"
  echo_info "Running POST /echo..."
  curl -sS -X POST "${BASE_INVOKE_URL}/echo" -H "Content-Type: application/json" -d '{"msg":"hello gateway"}' || echo_err "POST /echo failed."
  echo -e "\n"
  echo_info "Running GET /users/123..."
  curl -sS "${BASE_INVOKE_URL}/users/123" || echo_err "GET /users/123 failed."
  echo -e "\n"
  echo_ok "Smoke tests finished."
else
  echo_info "Skipping smoke tests. Start your Node app (on port 3000) and call the endpoints printed above."
fi

echo_ok "Script completed successfully."
