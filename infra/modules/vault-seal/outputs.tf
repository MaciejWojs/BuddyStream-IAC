output "key_arn" {
  description = "ARN klucza KMS."
  value       = aws_kms_key.this.arn
}
