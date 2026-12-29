terraform {
  # Hasła jednorazowe (ephemeral) i pola, które nie trafiają do stanu.
  required_version = ">= 1.11"

  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.0"
    }
  }
}

# Adres i token z VAULT_ADDR i VAULT_TOKEN.
provider "vault" {}
