output "url" {
  description = "Publiczny adres aplikacji."
  value       = "https://${coalesce(var.domain_name, aws_cloudfront_distribution.this.domain_name)}"
}

output "cloudfront_domain" {
  description = "Adres CloudFront, na który ma wskazywać domena."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "origin_secret" {
  description = "Wartość nagłówka X-Origin-Verify, bez którego serwer ma odrzucać żądania."
  value       = random_password.origin.result
  sensitive   = true
}

output "web_acl_arn" {
  description = "ARN web ACL podpiętego do CloudFront."
  value       = aws_wafv2_web_acl.this.arn
}
