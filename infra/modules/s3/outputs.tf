output "bucket_name" {
  description = "Nazwa bucketa."
  value       = aws_s3_bucket.main.bucket
}

output "bucket_arn" {
  description = "ARN bucketa."
  value       = aws_s3_bucket.main.arn
}

output "bucket_domain_name" {
  description = "Adres bucketa w jego regionie, dla CloudFront."
  value       = aws_s3_bucket.main.bucket_regional_domain_name
}
