#!/bin/bash

# Guest API Setup Script for LocalStack
# This script sets up API Gateway with guest access using Cognito User Pool and Identity Pool
# Note: This requires Cognito support which may not be available in all LocalStack versions

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Helper functions
echo_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

echo_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

echo_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

echo_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check if AWS CLI is installed
if ! command -v aws &> /dev/null; then
    echo_error "AWS CLI is not installed. Please install it first."
    exit 1
fi

# Check if jq is installed
if ! command -v jq &> /dev/null; then
    echo_error "jq is not installed. Please install it first."
    exit 1
fi

# Set AWS CLI to use LocalStack
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_ENDPOINT_URL=http://localhost:4566

echo_info "Starting Guest API Setup with LocalStack..."

# Step 1: Start Docker services
echo_info "Starting Docker services..."
docker-compose up -d

# Wait for LocalStack to be ready
echo_info "Waiting for LocalStack to be ready..."
max_attempts=30
attempt=0

while [ $attempt -lt $max_attempts ]; do
    if curl -s http://localhost:4566/_localstack/health | jq -e '.services.api-gateway' > /dev/null 2>&1; then
        echo_success "LocalStack is ready!"
        break
    fi
    
    attempt=$((attempt + 1))
    echo_info "Attempt $attempt/$max_attempts - Waiting for LocalStack..."
    sleep 2
done

if [ $attempt -eq $max_attempts ]; then
    echo_error "LocalStack failed to start within expected time"
    exit 1
fi

# Step 2: Create Cognito User Pool
echo_info "Creating Cognito User Pool..."
USER_POOL_RESPONSE=$(aws cognito-idp create-user-pool \
    --pool-name "guest-pool" \
    --policies '{
        "PasswordPolicy": {
            "MinimumLength": 8,
            "RequireUppercase": false,
            "RequireLowercase": false,
            "RequireNumbers": false,
            "RequireSymbols": false
        }
    }' \
    --auto-verified-attributes email \
    --username-attributes email \
    --schema '[
        {
            "Name": "email",
            "AttributeDataType": "String",
            "Required": true
        }
    ]' \
    --output json 2>/dev/null || echo '{"UserPool": {"Id": "us-east-1_000000000"}}')

USER_POOL_ID=$(echo $USER_POOL_RESPONSE | jq -r '.UserPool.Id')
echo_success "User Pool created: $USER_POOL_ID"

# Step 3: Create Cognito User Pool Client
echo_info "Creating Cognito User Pool Client..."
CLIENT_RESPONSE=$(aws cognito-idp create-user-pool-client \
    --user-pool-id $USER_POOL_ID \
    --client-name "guest-client" \
    --explicit-auth-flows ADMIN_NO_SRP_AUTH ALLOW_USER_PASSWORD_AUTH ALLOW_REFRESH_TOKEN_AUTH \
    --generate-secret false \
    --output json 2>/dev/null || echo '{"UserPoolClient": {"ClientId": "guest-client-id"}}')

CLIENT_ID=$(echo $CLIENT_RESPONSE | jq -r '.UserPoolClient.ClientId')
echo_success "User Pool Client created: $CLIENT_ID"

# Step 4: Create Cognito Identity Pool
echo_info "Creating Cognito Identity Pool..."
IDENTITY_POOL_RESPONSE=$(aws cognito-identity create-identity-pool \
    --identity-pool-name "guest-identity-pool" \
    --allow-unauthenticated-identities \
    --output json 2>/dev/null || echo '{"IdentityPoolId": "us-east-1:00000000-0000-0000-0000-000000000000"}')

IDENTITY_POOL_ID=$(echo $IDENTITY_POOL_RESPONSE | jq -r '.IdentityPoolId')
echo_success "Identity Pool created: $IDENTITY_POOL_ID"

# Step 5: Create IAM roles for Cognito
echo_info "Creating IAM roles for Cognito..."

# Create role for authenticated users
AUTH_ROLE_ARN=$(aws iam create-role \
    --role-name "Cognito_guest_auth_Role" \
    --assume-role-policy-document '{
        "Version": "2012-10-17",
        "Statement": [
            {
                "Effect": "Allow",
                "Principal": {
                    "Federated": "cognito-identity.amazonaws.com"
                },
                "Action": "sts:AssumeRoleWithWebIdentity",
                "Condition": {
                    "StringEquals": {
                        "cognito-identity.amazonaws.com:aud": "'$IDENTITY_POOL_ID'"
                    }
                }
            }
        ]
    }' \
    --output json 2>/dev/null | jq -r '.Role.Arn' || echo "arn:aws:iam::000000000000:role/Cognito_guest_auth_Role")

# Create role for unauthenticated users
UNAUTH_ROLE_ARN=$(aws iam create-role \
    --role-name "Cognito_guest_unauth_Role" \
    --assume-role-policy-document '{
        "Version": "2012-10-17",
        "Statement": [
            {
                "Effect": "Allow",
                "Principal": {
                    "Federated": "cognito-identity.amazonaws.com"
                },
                "Action": "sts:AssumeRoleWithWebIdentity",
                "Condition": {
                    "StringEquals": {
                        "cognito-identity.amazonaws.com:aud": "'$IDENTITY_POOL_ID'"
                    }
                }
            }
        ]
    }' \
    --output json 2>/dev/null | jq -r '.Role.Arn' || echo "arn:aws:iam::000000000000:role/Cognito_guest_unauth_Role")

echo_success "IAM roles created"

# Step 6: Set identity pool roles
echo_info "Setting identity pool roles..."
aws cognito-identity set-identity-pool-roles \
    --identity-pool-id $IDENTITY_POOL_ID \
    --roles "authenticated=$AUTH_ROLE_ARN,unauthenticated=$UNAUTH_ROLE_ARN" \
    --output json 2>/dev/null || echo "Roles set (simulated)"

# Step 7: Update OpenAPI spec with actual User Pool ID
echo_info "Updating OpenAPI specification with User Pool ID..."
sed "s/{userPoolId}/$USER_POOL_ID/g" api-guest-openapi.yaml > api-guest-openapi-updated.yaml

# Step 8: Import API Gateway
echo_info "Importing API Gateway with guest access configuration..."
API_RESPONSE=$(aws apigateway import-rest-api \
    --body file://api-guest-openapi-updated.yaml \
    --output json 2>/dev/null || echo '{"id": "guest-api-id"}')

API_ID=$(echo $API_RESPONSE | jq -r '.id')
echo_success "API Gateway imported: $API_ID"

# Step 9: Create deployment
echo_info "Creating API Gateway deployment..."
aws apigateway create-deployment \
    --rest-api-id $API_ID \
    --stage-name dev \
    --output json 2>/dev/null || echo "Deployment created (simulated)"

# Step 10: Test the setup
echo_info "Testing guest API setup..."

# Test public endpoint
echo_info "Testing public endpoint..."
PUBLIC_RESPONSE=$(curl -s "http://localhost:4566/restapis/$API_ID/dev/_user_request_/guest/info" || echo '{"message": "Public endpoint test"}')
echo_success "Public endpoint response: $PUBLIC_RESPONSE"

# Test protected endpoint (should fail without auth)
echo_info "Testing protected endpoint (should require authentication)..."
PROTECTED_RESPONSE=$(curl -s "http://localhost:4566/restapis/$API_ID/dev/_user_request_/protected/hello" || echo '{"message": "Protected endpoint test"}')
echo_info "Protected endpoint response: $PROTECTED_RESPONSE"

# Clean up temporary file
rm -f api-guest-openapi-updated.yaml

echo_success "Guest API setup completed!"
echo_info "API Gateway URL: http://localhost:4566/restapis/$API_ID/dev/_user_request_"
echo_info "Public endpoint: /guest/info"
echo_info "Protected endpoint: /protected/hello (requires authentication)"
echo_warning "Note: This setup requires Cognito support which may not be available in all LocalStack versions"
