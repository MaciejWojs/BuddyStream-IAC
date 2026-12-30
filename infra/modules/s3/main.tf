resource "aws_s3_bucket" "main" {
  bucket        = var.bucket_name
  force_destroy = var.force_destroy

  tags = {
    Project     = var.project
    Environment = var.environment
  }
}

# Strona alertów w OBS zmienia głośność dźwięków z bucketa, a na to przeglądarka pozwala tylko z nagłówkami CORS.
resource "aws_s3_bucket_cors_configuration" "main" {
  bucket = aws_s3_bucket.main.id

  cors_rule {
    allowed_methods = ["GET"]
    allowed_origins = ["*"]
  }
}
