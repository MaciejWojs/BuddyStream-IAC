locals {
  # Kto może czytać które sekrety.
  readers = {
    backend = {
      service_account = "backend-sa"
      namespace       = "main"
      paths           = ["secret/data/backend", "database/static-creds/backend"]
    }
    grafana = {
      service_account = "monitoring-grafana"
      namespace       = "monitoring"
      paths           = ["secret/data/grafana"]
    }
  }
}

resource "vault_mount" "secret" {
  path    = "secret"
  type    = "kv"
  options = { version = "2" }
}

resource "vault_auth_backend" "kubernetes" {
  type = "kubernetes"
}

resource "vault_kubernetes_auth_backend_config" "this" {
  backend         = vault_auth_backend.kubernetes.path
  kubernetes_host = "https://kubernetes.default.svc"
}

resource "vault_policy" "reader" {
  for_each = local.readers

  name = each.key
  policy = join("\n", [for path in each.value.paths : <<-EOT
    path "${path}" {
      capabilities = ["read"]
    }
  EOT
  ])
}

resource "vault_kubernetes_auth_backend_role" "reader" {
  for_each = local.readers

  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = each.key
  bound_service_account_names      = [each.value.service_account]
  bound_service_account_namespaces = [each.value.namespace]
  audience                         = "vault"
  token_policies                   = [vault_policy.reader[each.key].name]
  token_ttl                        = 3600
}

# Losowane przy każdym apply, ale zapisywane tylko po zmianie wersji.
ephemeral "random_password" "grafana" {
  length = 32
}

resource "vault_kv_secret_v2" "grafana" {
  mount = vault_mount.secret.path
  name  = "grafana"
  data_json_wo = jsonencode({
    admin-user     = "admin"
    admin-password = ephemeral.random_password.grafana.result
  })
  data_json_wo_version = var.grafana_password_version
}
