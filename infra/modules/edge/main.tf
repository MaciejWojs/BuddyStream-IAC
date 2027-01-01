locals {
  tags = {
    Project     = var.project
    Environment = var.environment
  }

  server = regex("^(?P<scheme>https?)://(?P<host>.+)$", var.server_url)
  api    = regex("^https://(?P<host>[^/]+)(?P<path>/.+)$", var.api_invoke_url)

  # Kolejność ma znaczenie, wygrywa pierwsza pasująca ścieżka. Reszta API idzie przez bramę.
  direct_paths = [
    # Czat. REST API nie przepuszcza WebSocketów.
    "/socket.io/*",
    # SSE. Brama zbiera całą odpowiedź, zanim ją odda.
    "/api/v1/*events",
    "/api/v1/statistics/live",
    # Dźwięk alertu może mieć 12 MB, a brama przyjmuje najwyżej 10 MB.
    "/api/v1/users/me/alerts/*/sound",
  ]
  all_methods = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
}

# CloudFront dokłada tę wartość do żądań, a serwer odrzuca żądania bez niej. Inaczej dałoby się ominąć WAF,
# wołając serwer albo bramę wprost.
resource "random_password" "origin" {
  length  = 48
  special = false
}

# WAF dla CloudFront musi być w us-east-1. Tutaj widzi prawdziwe adresy widzów, za CloudFrontem już nie.
resource "aws_wafv2_web_acl" "this" {
  region = "us-east-1"
  name   = var.name
  scope  = "CLOUDFRONT"
  tags   = local.tags

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = [
      { name = "register", limit = var.register_limit, path = "/api/v1/auth/register" },
      { name = "api", limit = var.rate_limit, path = "/api/" },
    ]

    content {
      name     = rule.value.name
      priority = rule.key

      action {
        block {
          custom_response {
            response_code = 429
          }
        }
      }

      statement {
        rate_based_statement {
          aggregate_key_type    = "IP"
          evaluation_window_sec = 300
          limit                 = rule.value.limit

          scope_down_statement {
            byte_match_statement {
              positional_constraint = "STARTS_WITH"
              search_string         = rule.value.path

              field_to_match {
                uri_path {}
              }

              # Inaczej wystarczyłoby zapisać jedną literę adresu jako %72.
              text_transformation {
                priority = 0
                type     = "URL_DECODE"
              }

              text_transformation {
                priority = 1
                type     = "NORMALIZE_PATH"
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "${var.name}-${rule.value.name}"
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = var.name
    sampled_requests_enabled   = true
  }
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all" {
  name = "Managed-AllViewer"
}

# Brama rozpoznaje po nagłówku Host, do którego API idzie żądanie.
data "aws_cloudfront_origin_request_policy" "all_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

# HSTS, nosniff, Referrer-Policy i zakaz osadzania w obcych ramkach.
data "aws_cloudfront_response_headers_policy" "security" {
  name = "Managed-SecurityHeadersPolicy"
}

resource "aws_cloudfront_origin_access_control" "assets" {
  name                              = "${var.name}-assets"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# W buckecie klucze nie mają przedrostka `assets/`.
resource "aws_cloudfront_function" "assets" {
  name    = "${var.name}-assets"
  runtime = "cloudfront-js-2.0"
  code    = <<-JS
    function handler(event) {
      const request = event.request
      request.uri = request.uri.replace('/assets/', '/')
      return request
    }
  JS
}

resource "aws_cloudfront_distribution" "this" {
  comment      = var.name
  enabled      = true
  http_version = "http2and3"
  # Tylko Europa i Ameryka Północna, najtańszy zestaw lokalizacji.
  price_class = "PriceClass_100"
  web_acl_id  = aws_wafv2_web_acl.this.arn
  tags        = local.tags

  origin {
    domain_name = local.server.host
    origin_id   = "server"

    custom_header {
      name  = "X-Origin-Verify"
      value = random_password.origin.result
    }

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "${local.server.scheme}-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  origin {
    domain_name = local.api.host
    origin_id   = "api"
    origin_path = local.api.path

    # Brama przekazuje ten nagłówek dalej, do serwera.
    custom_header {
      name  = "X-Origin-Verify"
      value = random_password.origin.result
    }

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  origin {
    domain_name              = var.assets_bucket.domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.assets.id
    origin_id                = "assets"
  }

  dynamic "ordered_cache_behavior" {
    for_each = local.direct_paths

    content {
      path_pattern               = ordered_cache_behavior.value
      allowed_methods            = local.all_methods
      cached_methods             = ["GET", "HEAD"]
      cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
      origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all.id
      response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
      target_origin_id           = "server"
      viewer_protocol_policy     = "redirect-to-https"
    }
  }

  ordered_cache_behavior {
    path_pattern               = "/api/*"
    allowed_methods            = local.all_methods
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_except_host.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    target_origin_id           = "api"
    viewer_protocol_policy     = "redirect-to-https"
  }

  ordered_cache_behavior {
    path_pattern               = "/assets/*"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    target_origin_id           = "assets"
    viewer_protocol_policy     = "redirect-to-https"

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.assets.arn
    }
  }

  # Pliki Nuxta mają w nazwie skrót treści, więc mogą zostać w pamięci CloudFront.
  ordered_cache_behavior {
    path_pattern               = "/_nuxt/*"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
    compress                   = true
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    target_origin_id           = "server"
    viewer_protocol_policy     = "redirect-to-https"
  }

  default_cache_behavior {
    allowed_methods            = local.all_methods
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    target_origin_id           = "server"
    viewer_protocol_policy     = "redirect-to-https"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  aliases = var.domain_name == null ? [] : [var.domain_name]

  viewer_certificate {
    cloudfront_default_certificate = var.domain_name == null
    acm_certificate_arn            = one(data.aws_acm_certificate.this[*].arn)
    minimum_protocol_version       = var.domain_name == null ? null : "TLSv1.2_2021"
    ssl_support_method             = var.domain_name == null ? null : "sni-only"
  }
}

data "aws_iam_policy_document" "assets" {
  statement {
    actions = ["s3:GetObject"]
    # Bez `incoming/`, bo tam leżą zdjęcia jeszcze nieprzetworzone, na przykład z miejscem wykonania.
    resources = [for prefix in ["alerts", "avatars", "thumbnails"] : "${var.assets_bucket.arn}/${prefix}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.this.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "assets" {
  bucket = var.assets_bucket.name
  policy = data.aws_iam_policy_document.assets.json
}

data "aws_acm_certificate" "this" {
  count = var.domain_name == null ? 0 : 1

  region   = "us-east-1"
  domain   = var.domain_name
  statuses = ["ISSUED"]
}
