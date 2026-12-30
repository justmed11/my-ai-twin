param(
    [Parameter(Mandatory=$true)]
    [string]$Environment,
    [string]$ProjectName = "twin"
)

$ErrorActionPreference = "Stop"

# Native commands (aws, terraform) don't stop the script on failure, so check them
function Assert-LastExit($Step) {
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Error: $Step failed (exit code $LASTEXITCODE)" -ForegroundColor Red
        exit 1
    }
}

# Validate environment parameter (case-sensitive)
if ($Environment -cnotmatch '^(dev|test|prod)$') {
    Write-Host "Error: Invalid environment '$Environment'" -ForegroundColor Red
    Write-Host "Available environments: dev, test, prod" -ForegroundColor Yellow
    exit 1
}

Write-Host "Preparing to destroy $ProjectName-$Environment infrastructure..." -ForegroundColor Yellow

# Navigate to terraform directory
Set-Location (Join-Path $PSScriptRoot "../terraform")

$awsAccountId = aws sts get-caller-identity --query Account --output text
Assert-LastExit "AWS identity lookup"
$awsRegion = if ($env:DEFAULT_AWS_REGION) { $env:DEFAULT_AWS_REGION } else { "us-east-1" }

terraform init -input=false -reconfigure `
  -backend-config="bucket=twin-terraform-state-$awsAccountId" `
  -backend-config="key=$Environment/terraform.tfstate" `
  -backend-config="region=$awsRegion" `
  -backend-config="dynamodb_table=twin-terraform-locks" `
  -backend-config="encrypt=true"
Assert-LastExit "terraform init"

# Check if workspace exists (exact name match)
$workspaces = terraform workspace list | ForEach-Object { $_.Trim(" *") }
Assert-LastExit "terraform workspace list"
if ($workspaces -cnotcontains $Environment) {
    Write-Host "Error: Workspace '$Environment' does not exist" -ForegroundColor Red
    Write-Host "Available workspaces:" -ForegroundColor Yellow
    terraform workspace list
    exit 1
}

terraform workspace select $Environment
Assert-LastExit "terraform workspace select"

Write-Host "Emptying S3 buckets..." -ForegroundColor Yellow

# With a custom domain the frontend bucket is named after the domain, so read it from state.
# A missing output must not stop the script.
$ErrorActionPreference = "Continue"
$FrontendBucket = terraform output -raw s3_frontend_bucket 2>$null
if ($FrontendBucket -notmatch '^[a-z0-9.-]+$') {
    $FrontendBucket = "$ProjectName-$Environment-frontend-$awsAccountId"
}
$MemoryBucket = "$ProjectName-$Environment-memory-$awsAccountId"

foreach ($Bucket in @($FrontendBucket, $MemoryBucket)) {
    aws s3 ls "s3://$Bucket" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  Emptying $Bucket..." -ForegroundColor Gray
        aws s3 rm "s3://$Bucket" --recursive
        Assert-LastExit "Emptying $Bucket"
    } else {
        Write-Host "  $Bucket not found or not accessible, skipping" -ForegroundColor Gray
    }
}

Write-Host "Running terraform destroy..." -ForegroundColor Yellow

if ($Environment -eq "prod" -and (Test-Path "prod.tfvars")) {
    terraform destroy -var-file="prod.tfvars" -var="project_name=$ProjectName" -var="environment=$Environment" -auto-approve
} else {
    terraform destroy -var="project_name=$ProjectName" -var="environment=$Environment" -auto-approve
}
Assert-LastExit "terraform destroy"

Write-Host "Infrastructure for $Environment has been destroyed!" -ForegroundColor Green
Write-Host ""
Write-Host "  To remove the workspace completely, run:" -ForegroundColor Cyan
Write-Host "   terraform workspace select default" -ForegroundColor White
Write-Host "   terraform workspace delete $Environment" -ForegroundColor White