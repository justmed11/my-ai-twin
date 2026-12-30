param(
    [string]$Environment = "dev",   # dev | test | prod
    [string]$ProjectName = "twin"
)
$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path $PSScriptRoot -Parent

# Read INTERNAI_API_KEY from backend/.env (never hardcode it in tfvars)
$EnvFile = Join-Path $ProjectRoot "backend\.env"
$InternaiKey = ""
if (Test-Path $EnvFile) {
    $line = Get-Content $EnvFile | Where-Object { $_ -match '^\s*INTERNAI_API_KEY\s*=' } | Select-Object -First 1
    if ($line) { $InternaiKey = ($line -split '=', 2)[1].Trim().Trim('"').Trim("'") }
}
if (-not $InternaiKey) {
    throw "INTERNAI_API_KEY not found in backend\.env"
}

Write-Host "Deploying $ProjectName to $Environment ..." -ForegroundColor Green

# 1. Build Lambda package
Write-Host "Building Lambda package..." -ForegroundColor Yellow
Set-Location backend
uv run deploy.py
Set-Location ..

# 2. Terraform workspace & apply
Set-Location terraform
$awsAccountId = aws sts get-caller-identity --query Account --output text
$awsRegion = if ($env:DEFAULT_AWS_REGION) { $env:DEFAULT_AWS_REGION } else { "us-east-1" }
terraform init -input=false `
  -backend-config="bucket=twin-terraform-state-$awsAccountId" `
  -backend-config="key=$Environment/terraform.tfstate" `
  -backend-config="region=$awsRegion" `
  -backend-config="dynamodb_table=twin-terraform-locks" `
  -backend-config="encrypt=true"

if (-not (terraform workspace list | Select-String $Environment)) {
    terraform workspace new $Environment
} else {
    terraform workspace select $Environment
}

$TfArgs = @(
    "apply",
    "-var=project_name=$ProjectName",
    "-var=environment=$Environment",
    "-var=internai_api_key=$InternaiKey",
    "-auto-approve"
)
if ($Environment -eq "prod" -and (Test-Path "prod.tfvars")) {
    $TfArgs = @("apply", "-var-file=prod.tfvars") + $TfArgs[1..($TfArgs.Length - 1)]
}
terraform @TfArgs

$ApiUrl         = terraform output -raw api_gateway_url
$FrontendBucket = terraform output -raw s3_frontend_bucket
$CustomUrl      = terraform output -raw custom_domain_url

# 3. Build + deploy frontend
Set-Location ..\frontend

Write-Host "Setting API URL for production..." -ForegroundColor Yellow
"NEXT_PUBLIC_API_URL=$ApiUrl" | Out-File .env.production -Encoding utf8

npm install
npm run build
aws s3 sync .\out "s3://$FrontendBucket/" --delete --cache-control "no-cache"
Set-Location ..

# 4. Final summary
$SiteUrl = terraform -chdir=terraform output -raw website_url
Write-Host "Deployment complete!" -ForegroundColor Green
Write-Host "Website URL    : $SiteUrl" -ForegroundColor Cyan
if ($CustomUrl) {
    Write-Host "Custom domain  : $CustomUrl" -ForegroundColor Cyan
    Write-Host "  (add a CNAME at your DNS provider: $CustomUrl -> $FrontendBucket.s3-website-us-east-1.amazonaws.com)" -ForegroundColor DarkGray
}
Write-Host "API Gateway    : $ApiUrl" -ForegroundColor Cyan
