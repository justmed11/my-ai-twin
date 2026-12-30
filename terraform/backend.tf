terraform {
  backend "s3" {
    # Bucket, key, region, dynamodb_table, encrypt are set via -backend-config
    # in the deploy/destroy scripts. This file just declares the backend type.
  }
}