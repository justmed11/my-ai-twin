#!/bin/bash
set -e

ENVIRONMENT=${1:-dev}          # dev | test | prod
PROJECT_NAME=${2:-twin}

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# GitHub Actions supplies the key as an environment variable; local runs can use .env.
ENV_FILE="$PROJECT_ROOT/backend/.env"
INTERNAI_KEY="${INTERNAI_API_KEY:-}"
if [ -z "$INTERNAI_KEY" ] && [ -f "$ENV_FILE" ]; then
  INTERNAI_KEY=$(grep -E '^\s*INTERNAI_API_KEY\s*=' "$ENV_FILE" | head -n1 | cut -d'=' -f2- | tr -d '"' | tr -d "'" | xargs)
fi
if [ -z "$INTERNAI_KEY" ]; then
  echo "ERROR: INTERNAI_API_KEY is not set and was not found in backend/.env" >&2
  exit 1
fi

echo "Deploying ${PROJECT_NAME} to ${ENVIRONMENT}..."

# 1. Build Lambda package
cd "$PROJECT_ROOT"
echo "Building Lambda package..."
(cd backend && uv run deploy.py)

# 2. Terraform workspace & apply
cd terraform
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=${DEFAULT_AWS_REGION:-us-east-1}
terraform init -input=false \
  -backend-config="bucket=twin-terraform-state-${AWS_ACCOUNT_ID}" \
  -backend-config="key=${ENVIRONMENT}/terraform.tfstate" \
  -backend-config="region=${AWS_REGION}" \
  -backend-config="dynamodb_table=twin-terraform-locks" \
  -backend-config="encrypt=true"

if ! terraform workspace list | grep -q "$ENVIRONMENT"; then
  terraform workspace new "$ENVIRONMENT"
else
  terraform workspace select "$ENVIRONMENT"
fi

if [ "$ENVIRONMENT" = "prod" ] && [ -f prod.tfvars ]; then
  TF_APPLY_CMD=(terraform apply -var-file=prod.tfvars -var="project_name=$PROJECT_NAME" -var="environment=$ENVIRONMENT" -var="internai_api_key=$INTERNAI_KEY" -auto-approve)
else
  TF_APPLY_CMD=(terraform apply -var="project_name=$PROJECT_NAME" -var="environment=$ENVIRONMENT" -var="internai_api_key=$INTERNAI_KEY" -auto-approve)
fi

echo "Applying Terraform..."
"${TF_APPLY_CMD[@]}"

API_URL=$(terraform output -raw api_gateway_url)
FRONTEND_BUCKET=$(terraform output -raw s3_frontend_bucket)
CUSTOM_URL=$(terraform output -raw custom_domain_url 2>/dev/null || true)

# 3. Build + deploy frontend
cd ../frontend

echo "Setting API URL for production..."
echo "NEXT_PUBLIC_API_URL=$API_URL" > .env.production

npm install
npm run build
aws s3 sync ./out "s3://$FRONTEND_BUCKET/" --delete --cache-control "no-cache"
cd ..

# 4. Final messages
echo ""
echo "Deployment complete!"
echo "Website URL    : $(terraform -chdir=terraform output -raw website_url)"
if [ -n "$CUSTOM_URL" ]; then
  echo "Custom domain  : $CUSTOM_URL"
  echo "  (add a CNAME at your DNS provider: $CUSTOM_URL -> $FRONTEND_BUCKET.s3-website-us-east-1.amazonaws.com)"
fi
echo "API Gateway    : $API_URL"
