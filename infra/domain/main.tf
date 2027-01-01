# Osobny stan: `tofu destroy` aplikacji nie usuwa certyfikatu, więc nie trzeba go potwierdzać od nowa.
variable "domain_name" {
  description = "Domena aplikacji."
  type        = string
  default     = "buddystream.pl"
}

# CloudFront przyjmuje certyfikaty tylko z us-east-1.
resource "aws_acm_certificate" "this" {
  region            = "us-east-1"
  domain_name       = var.domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

output "validation_record" {
  description = "Rekord CNAME do dodania w Cloudflare. AWS wystawia i odnawia certyfikat, dopóki go widzi."
  value = one([for option in aws_acm_certificate.this.domain_validation_options : {
    name  = option.resource_record_name
    value = option.resource_record_value
  }])
}
