provider "aws" {
  region     = var.aws_region
  access_key = var.aws_access_key
  secret_key = var.aws_secret_key

  skip_credentials_validation = var.skip_aws_checks
  skip_metadata_api_check     = var.skip_aws_checks
  skip_requesting_account_id  = var.skip_aws_checks
  s3_use_path_style           = var.s3_use_path_style

  # Null to zwykły adres AWS.
  endpoints {
    s3         = var.aws_s3_endpoint
    ec2        = var.aws_s3_endpoint
    eks        = var.aws_s3_endpoint
    iam        = var.aws_s3_endpoint
    kms        = var.aws_s3_endpoint
    sqs        = var.aws_s3_endpoint
    sts        = var.aws_s3_endpoint
    apigateway = var.aws_s3_endpoint
    wafv2      = var.aws_s3_endpoint
  }
}
