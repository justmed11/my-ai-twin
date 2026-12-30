#!/bin/bash
set -euo pipefail

if [ $# -eq 0 ]; then
    echo "Error: Environment parameter is required"
    echo "Usage: $0 <environment> [project_name]"
    echo "Available environments: dev, test, prod"
    exit 1
fi

ENVIRONMENT=$1
PROJECT_NAME=${2:-twin}

if [[ ! "$ENVIRONMENT" =~ ^(dev|test|prod)$ ]]; then
    echo "Error: Invalid environment '$ENVIRONMENT'"
    echo "Available environments: dev, test, prod"
    exit 1
fi

echo "Preparing to destroy ${PROJECT_NAME}-${ENVIRONMENT} infrastructure..."

# Navigate to terraform directory
cd "$(dirname "$0")/../terraform"

AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=${DEFAULT_AWS_REGION:-us-east-1}

terraform init -input=false -reconfigure \
  -backend-config="bucket=twin-terraform-state-${AWS_ACCOUNT_ID}" \
  -backend-config="key=${ENVIRONMENT}/terraform.tfstate" \
  -backend-config="region=${AWS_REGION}" \
  -backend-config="dynamodb_table=twin-terraform-locks" \
  -backend-config="encrypt=true"

# Check if workspace exists (exact name match)
if ! terraform workspace list | tr -d '* ' | grep -qx "$ENVIRONMENT"; then
    echo "Error: Workspace '$ENVIRONMENT' does not exist"
    echo "Available workspaces:"
    terraform workspace list
    exit 1
fi

terraform workspace select "$ENVIRONMENT"

echo "Emptying S3 buckets..."

# With a custom domain the frontend bucket is named after the domain, so read it from state
FRONTEND_BUCKET=$(terraform output -raw s3_frontend_bucket 2>/dev/null || true)
if [[ ! "$FRONTEND_BUCKET" =~ ^[a-z0-9.-]+$ ]]; then
    FRONTEND_BUCKET="${PROJECT_NAME}-${ENVIRONMENT}-frontend-${AWS_ACCOUNT_ID}"
fi
MEMORY_BUCKET="${PROJECT_NAME}-${ENVIRONMENT}-memory-${AWS_ACCOUNT_ID}"

for BUCKET in "$FRONTEND_BUCKET" "$MEMORY_BUCKET"; do
    if aws s3 ls "s3://$BUCKET" >/dev/null 2>&1; then
        echo "  Emptying $BUCKET..."
        aws s3 rm "s3://$BUCKET" --recursive
    else
        echo "  $BUCKET not found or not accessible, skipping"
    fi
done

echo "Running terraform destroy..."

if [ "$ENVIRONMENT" = "prod" ] && [ -f "prod.tfvars" ]; then
    terraform destroy -var-file=prod.tfvars -var="project_name=$PROJECT_NAME" -var="environment=$ENVIRONMENT" -auto-approve
else
    terraform destroy -var="project_name=$PROJECT_NAME" -var="environment=$ENVIRONMENT" -auto-approve
fi

echo "Infrastructure for ${ENVIRONMENT} has been destroyed!"
echo ""
echo "To remove the workspace completely, run:"
echo "   terraform workspace select default"
echo "   terraform workspace delete $ENVIRONMENT"