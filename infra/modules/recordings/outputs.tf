output "bucket_name" {
  description = "Bucket, do którego IVS zapisuje nagrania."
  value       = aws_s3_bucket.recordings.bucket
}

output "configuration_arn" {
  description = "ARN konfiguracji nagrywania, podawany przy tworzeniu kanału IVS."
  value       = aws_ivs_recording_configuration.main.arn
}

output "url" {
  description = "Adres CloudFront, z którego odtwarza się nagrania."
  value       = "https://${aws_cloudfront_distribution.recordings.domain_name}"
}

output "read_policy_arn" {
  description = "Polityka IAM z odczytem nagrań, do podpięcia do tożsamości backendu."
  value       = aws_iam_policy.backend_read.arn
}
