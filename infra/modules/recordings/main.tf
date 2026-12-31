locals {
  tags = {
    Project     = var.project
    Environment = var.environment
  }
}

# Nazwy bucketów są wspólne dla całego AWS, dlatego do prefiksu dochodzi losowa końcówka.
resource "aws_s3_bucket" "recordings" {
  bucket_prefix = "${var.name}-"
  force_destroy = var.force_destroy
  tags          = local.tags
}

resource "aws_s3_bucket_lifecycle_configuration" "recordings" {
  bucket = aws_s3_bucket.recordings.id

  rule {
    id     = "expire"
    status = "Enabled"

    filter {}

    expiration {
      days = var.retention_days
    }
  }
}

# IVS nie pozwala zmienić konfiguracji. Każda zmiana tworzy nową, a kanały trzeba przepiąć na jej ARN.
resource "aws_ivs_recording_configuration" "main" {
  name                               = var.name
  recording_reconnect_window_seconds = var.reconnect_window_seconds
  tags                               = local.tags

  destination_configuration {
    s3 {
      bucket_name = aws_s3_bucket.recordings.id
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_cloudfront_origin_access_control" "recordings" {
  name                              = var.name
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

# Gotowa Managed-SimpleCORS nie dodaje nagłówka, gdy żądanie ma np. `Priority`, a Chrome go wysyła.
resource "aws_cloudfront_response_headers_policy" "cors" {
  name = "${var.name}-cors"

  cors_config {
    access_control_allow_credentials = false
    origin_override                  = true

    access_control_allow_headers {
      items = ["*"]
    }

    access_control_allow_methods {
      items = ["GET", "HEAD"]
    }

    access_control_allow_origins {
      items = ["*"]
    }
  }
}

resource "aws_cloudfront_distribution" "recordings" {
  comment      = var.name
  enabled      = true
  http_version = "http2and3"
  # Tylko Europa i Ameryka Północna, najtańszy zestaw lokalizacji.
  price_class = "PriceClass_100"
  tags        = local.tags

  origin {
    domain_name              = aws_s3_bucket.recordings.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.recordings.id
    origin_id                = "recordings"
  }

  default_cache_behavior {
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.cors.id
    target_origin_id           = "recordings"
    viewer_protocol_policy     = "redirect-to-https"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

data "aws_iam_policy_document" "cloudfront_read" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.recordings.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.recordings.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "recordings" {
  bucket = aws_s3_bucket.recordings.id
  policy = data.aws_iam_policy_document.cloudfront_read.json
}

data "aws_iam_policy_document" "backend_read" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.recordings.arn}/*"]
  }

  # Backend zapisuje listy odtwarzania bez części, którą widział tylko nadawca.
  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.recordings.arn}/*/public.m3u8"]
  }

  # Nadawca może usunąć swoje nagranie, zanim zrobi to S3.
  statement {
    actions   = ["s3:DeleteObject"]
    resources = ["${aws_s3_bucket.recordings.arn}/*"]
  }

  # Bez warunku na prefiks: S3 odpowiada 404 na brak pliku tylko temu, kto może listować bucket. Inaczej zwraca 403,
  # a backend rozpoznaje po 404, że nagranie jeszcze trwa.
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.recordings.arn]
  }
}

# Sama polityka, bez roli i kluczy. Podpina się ją do tożsamości, z którą działa backend.
resource "aws_iam_policy" "backend_read" {
  name        = "${var.name}-read"
  description = "Odczyt nagran i zapis list odtwarzania przez backend"
  policy      = data.aws_iam_policy_document.backend_read.json
  tags        = local.tags
}
