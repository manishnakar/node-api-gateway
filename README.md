# LocalStack API Gateway Example

A complete example demonstrating how to set up LocalStack with API Gateway, Node.js backend, and OpenAPI specification integration.

## ⚡ Quick Status

| Setup Option | Status | Description |
|--------------|--------|-------------|
| **Basic API** | ✅ **Working** | No authentication, simple setup |
| **IAM Auth** | ✅ **Working** | IAM-based authentication (recommended) |
| **Cognito Auth** | ❌ **Not Supported** | Requires Cognito (tested & confirmed unavailable) |
| **Guest Access** | ❌ **Not Supported** | Requires Cognito (tested & confirmed unavailable) |

**Recommendation**: Use Basic API for simple projects or IAM Auth for projects requiring authentication.

## 📚 Reference Files

The following files are included for reference and educational purposes, but are **not currently functional** due to LocalStack limitations:

- **`cognito_api_setup.sh`** & **`api-cognito-openapi.yaml`**: Complete Cognito User Pool authentication setup
- **`guest_api_setup.sh`** & **`api-guest-openapi.yaml`**: Guest access with Cognito Identity Pool setup

These files demonstrate:
- How to configure Cognito User Pools and Identity Pools
- OpenAPI specifications with Cognito authentication
- Complete setup scripts for advanced authentication scenarios
- Best practices for API Gateway security configurations

**Note**: These reference implementations may work in future LocalStack versions or with different AWS service emulators that support Cognito.

### 🔬 **Test Results (September 2024)**

We tested the suggested Cognito approach with LocalStack 4.8.1.dev5:

```bash
# Test 1: Cognito User Pool
aws --endpoint-url=http://localhost:4566 cognito-idp create-user-pool --pool-name local-pool --region us-east-1
# Result: ❌ InternalFailure - Service not emulated

# Test 2: Cognito Identity Pool  
aws --endpoint-url=http://localhost:4566 cognito-identity create-identity-pool --identity-pool-name local-identity-pool --allow-unauthenticated-identities --region us-east-1
# Result: ❌ InternalFailure - Service not emulated
```

**Conclusion**: Both `cognito-idp` and `cognito-identity` services are not available in the current LocalStack version, confirming the reference files are for educational purposes only.

## 🚀 Features

- **LocalStack**: Local AWS services emulation (API Gateway, Lambda, S3, IAM)
- **Node.js Backend**: Express.js server with TypeScript
- **API Gateway**: OpenAPI specification integration
- **IAM Authentication**: User access keys and policy-based authentication
- **Docker Compose**: Easy container orchestration
- **Automated Setup**: One-command deployment scripts
- **Working Options**: Basic API and IAM authentication (Cognito not supported)

## 📋 Prerequisites

Before running this project, ensure you have the following installed:

- [Docker](https://docs.docker.com/get-docker/) and Docker Compose
- [Node.js](https://nodejs.org/) (v20 or higher)
- [AWS CLI](https://aws.amazon.com/cli/) (v2.30.1 or higher)
- [jq](https://stedolan.github.io/jq/) (for JSON processing)
- [LocalStack CLI](https://docs.localstack.cloud/getting-started/installation/#localstack-cli) (optional but recommended)

## 🏗️ Project Structure

```
example-localstack/
├── src/
│   └── index.ts              # Node.js Express server
├── api-proxy-openapi.yaml    # OpenAPI specification (no auth) ✅
├── api-cognito-openapi.yaml  # OpenAPI with Cognito auth (reference) 📚
├── api-guest-openapi.yaml    # OpenAPI with guest access (reference) 📚
├── basic_api_setup.sh        # Basic API setup (no authentication) ✅
├── iam_auth_setup.sh         # IAM authentication setup (recommended) ✅
├── cognito_api_setup.sh      # Cognito setup (reference) 📚
├── guest_api_setup.sh        # Guest access setup (reference) 📚
├── docker-compose.yml        # Docker services configuration
├── package.json              # Node.js dependencies
├── tsconfig.json            # TypeScript configuration
└── README.md                # This file
```

## 🚀 Quick Start

### Option 1: Basic API (No Authentication)

```bash
# Clone and setup
git clone <your-repo-url>
cd example-localstack
npm install

# Configure AWS CLI (for LocalStack)
aws configure set aws_access_key_id dummy
aws configure set aws_secret_access_key dummy
aws configure set default.region us-east-1

# Start basic API Gateway
./basic_api_setup.sh
```

This script will:
- Start LocalStack and Node.js containers
- Import the OpenAPI specification into API Gateway
- Create a deployment and stage
- Run smoke tests

### Option 2: With IAM Authentication

```bash
# Start everything with IAM authentication
./iam_auth_setup.sh
```

This script will:
- Start LocalStack and Node.js containers
- Create IAM User and Access Keys
- Create IAM Policy for API access
- Import the OpenAPI specification into API Gateway
- Create API Gateway deployment and stage
- Run authenticated smoke tests

**Note**: Cognito is not fully supported by LocalStack in the current version, so IAM authentication is used as an alternative.


## 🔧 Manual Setup (Alternative)

If you prefer to run services manually:

### Start LocalStack

```bash
docker-compose up -d localstack
```

### Start Node.js Backend

```bash
npm run dev
```

### Import API Gateway

```bash
aws --endpoint-url=http://localhost:4566 apigateway import-rest-api \
  --body "fileb://api-proxy-openapi.yaml" \
  --parameters endpointConfigurationTypes=REGIONAL \
  --region us-east-1
```

## 📡 API Endpoints

### Guest Access API (Public Endpoints)

- **GET** `/hello` - Returns a greeting message (public access)
- **POST** `/echo` - Echoes back the request body (public access)
- **GET** `/users/{id}` - Returns user information (public access)
- **GET** `/guest/info` - Returns guest-specific information (public access)

### Protected Endpoints

- **GET** `/protected/hello` - Returns protected greeting (authentication required)

### Authentication Options

#### 1. Public Access (No Authentication Required)
```bash
# Direct access to public endpoints
curl http://localhost:4566/restapis/{API_ID}/dev/_user_request_/hello
curl http://localhost:4566/restapis/{API_ID}/dev/_user_request_/guest/info
```

#### 2. Guest User Authentication
For protected endpoints, include the JWT token in the Authorization header:

```bash
# Get authentication token
TOKEN=$(aws --endpoint-url=http://localhost:4566 cognito-idp admin-initiate-auth \
  --user-pool-id {USER_POOL_ID} \
  --client-id {CLIENT_ID} \
  --auth-flow ADMIN_NO_SRP_AUTH \
  --auth-parameters USERNAME=test@example.com,PASSWORD=TestPass123! \
  --region us-east-1 \
  --query 'AuthenticationResult.AccessToken' --output text)

# Use token in API calls
curl -H "Authorization: Bearer $TOKEN" \
  http://localhost:4566/restapis/{API_ID}/dev/_user_request_/hello
```

### Example Usage

```bash
# Test the hello endpoint (with authentication)
curl -H "Authorization: Bearer $TOKEN" \
  http://localhost:4566/restapis/{API_ID}/dev/_user_request_/hello

# Test the echo endpoint (with authentication)
curl -X POST -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"message": "Hello API Gateway!"}' \
  http://localhost:4566/restapis/{API_ID}/dev/_user_request_/echo

# Test the users endpoint (with authentication)
curl -H "Authorization: Bearer $TOKEN" \
  http://localhost:4566/restapis/{API_ID}/dev/_user_request_/users/123
```

## 🐳 Docker Services

### LocalStack Container
- **Image**: `localstack/localstack:latest`
- **Port**: `4566`
- **Services**: API Gateway, Lambda, S3, IAM, Cognito
- **Environment**: Development mode with debug logging

### Node.js Container
- **Image**: `node:20-bullseye`
- **Port**: `3000`
- **Features**: TypeScript compilation, hot reload
- **Volume**: Project root mounted to `/app`

## 📝 OpenAPI Specification

The `api-proxy-openapi.yaml` file defines your API structure:

```yaml
openapi: 3.0.0
info:
  title: API Proxy
  version: 1.0.0
paths:
  /hello:
    get:
      responses:
        '200':
          description: Success
  /echo:
    post:
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
      responses:
        '200':
          description: Success
  /users/{id}:
    get:
      parameters:
        - name: id
          in: path
          required: true
          schema:
            type: string
      responses:
        '200':
          description: Success
```

## 🛠️ Development

### Available Scripts

```bash
npm run dev      # Start development server with hot reload
npm run build    # Compile TypeScript to JavaScript
npm start        # Start production server
```

### TypeScript Configuration

The project uses TypeScript with:
- Target: ES2020
- Module: CommonJS
- Strict mode enabled
- Source maps for debugging

### Dependencies

**Production:**
- `express` - Web framework

**Development:**
- `typescript` - TypeScript compiler
- `ts-node` - TypeScript execution
- `@types/express` - Express type definitions
- `@types/node` - Node.js type definitions

## 🔍 Troubleshooting

### Common Issues

1. **LocalStack not starting**
   ```bash
   docker logs example-localstack-localstack-1
   ```

2. **Node.js compilation errors**
   ```bash
   npm install
   npm run build
   ```

3. **AWS CLI credentials error**
   ```bash
   aws configure list
   aws configure set aws_access_key_id dummy
   aws configure set aws_secret_access_key dummy
   ```

4. **Port conflicts**
   - LocalStack: Port 4566
   - Node.js: Port 3000
   - Ensure these ports are available

### Health Checks

```bash
# Check LocalStack health
curl http://localhost:4566/_localstack/health

# Check Node.js backend
curl http://localhost:3000/hello

# Check LocalStack services
localstack status services
```

## 📚 LocalStack Services

This project uses the following LocalStack services:

- **API Gateway**: REST API management with Cognito authorization
- **Cognito**: User authentication and JWT token management
- **Lambda**: Serverless functions (available but not used in this example)
- **S3**: Object storage (available but not used in this example)
- **IAM**: Identity and access management (available but not used in this example)

## 🔐 Authentication

### Current Working Setup (IAM Authentication)

The IAM authentication setup creates:
- **IAM User**: `api-user`
- **Access Key ID**: `LKIAQAAAAAAAKBU4EABG`
- **Secret Access Key**: `BV6vkGy0Qs0duNCBF32rlnQu51nNS4wvndNiTpFU`
- **IAM Policy**: `APIUserPolicy`
- **API Gateway ID**: `t9k9cn6dqg`
- **Stage**: `dev`

### API Endpoints (Current Setup)
- **GET** → `http://localhost:4566/restapis/t9k9cn6dqg/dev/_user_request_/hello`
- **POST** → `http://localhost:4566/restapis/t9k9cn6dqg/dev/_user_request_/echo`
- **GET** → `http://localhost:4566/restapis/t9k9cn6dqg/dev/_user_request_/users/123`

### Using AWS Credentials
```bash
# Set environment variables
export AWS_ACCESS_KEY_ID=LKIAQAAAAAAAKBU4EABG
export AWS_SECRET_ACCESS_KEY=BV6vkGy0Qs0duNCBF32rlnQu51nNS4wvndNiTpFU

# Test API Gateway access
aws --endpoint-url=http://localhost:4566 apigateway get-rest-api --rest-api-id t9k9cn6dqg --region us-east-1
```

### Guest Access Configuration (Not Available)

The guest setup would create:
- **User Pool**: `localstack-guest-user-pool`
- **Identity Pool**: `localstack-guest-identity-pool`
- **User Pool Client**: `localstack-guest-client`
- **Guest Role**: `Cognito_localstack-guest-identity-pool_GuestRole`
- **Test Guest User**: `guest@example.com` / `GuestPass123!`

**❌ Not Available**: Guest access requires Cognito support which is not available in LocalStack. Use IAM authentication instead.

### Authentication Flows

#### 1. Public Access (No Authentication)
- Direct access to public endpoints
- No tokens or credentials required
- Perfect for guest users and public APIs

#### 2. Guest User Authentication
- Users authenticate with username/password
- Cognito returns JWT access tokens
- Tokens used for protected endpoints

#### 3. Anonymous Guest Access
- Temporary credentials for anonymous users
- Identity Pool provides temporary AWS credentials
- Useful for limited guest access to AWS services

### Token Management

```bash
# Get guest user access token
aws --endpoint-url=http://localhost:4566 cognito-idp admin-initiate-auth \
  --user-pool-id {USER_POOL_ID} \
  --client-id {CLIENT_ID} \
  --auth-flow ADMIN_NO_SRP_AUTH \
  --auth-parameters USERNAME=guest@example.com,PASSWORD=GuestPass123! \
  --region us-east-1

# Get anonymous guest credentials
aws --endpoint-url=http://localhost:4566 cognito-identity get-credentials-for-identity \
  --identity-id $(aws --endpoint-url=http://localhost:4566 cognito-identity get-id \
    --identity-pool-id {IDENTITY_POOL_ID} \
    --region us-east-1 \
    --query 'IdentityId' --output text) \
  --region us-east-1

# Create a new guest user
aws --endpoint-url=http://localhost:4566 cognito-idp admin-create-user \
  --user-pool-id {USER_POOL_ID} \
  --username newguest@example.com \
  --user-attributes Name=email,Value=newguest@example.com Name=email_verified,Value=true \
  --temporary-password TempPass123! \
  --region us-east-1
```

## 🔗 Useful Links

- [LocalStack Documentation](https://docs.localstack.cloud/)
- [AWS API Gateway Documentation](https://docs.aws.amazon.com/apigateway/)
- [Express.js Documentation](https://expressjs.com/)
- [OpenAPI Specification](https://swagger.io/specification/)

## 📄 License

This project is for educational purposes. Feel free to use and modify as needed.

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## 📞 Support

If you encounter any issues:

1. Check the troubleshooting section above
2. Review LocalStack logs: `docker logs example-localstack-localstack-1`
3. Check Node.js logs: `docker logs example-localstack-node-app-1`
4. Ensure all prerequisites are installed correctly

---

**Happy coding! 🎉**
