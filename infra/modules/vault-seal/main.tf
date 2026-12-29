# Tym kluczem Vault odblokowuje się sam po restarcie. Bez klucza jego danych nie da się odczytać.
resource "aws_kms_key" "this" {
  description = "Odblokowanie Vault"

  tags = {
    Project     = var.project
    Environment = var.environment
  }
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name}-vault"
  target_key_id = aws_kms_key.this.key_id
}
