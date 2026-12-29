# Vault sam zmienia hasło konta `backend` w PostgreSQL. Oba konta zakłada SQL z README.
resource "vault_mount" "database" {
  path = "database"
  type = "database"
}

resource "vault_database_secret_backend_connection" "postgres" {
  backend       = vault_mount.database.path
  name          = "postgres"
  allowed_roles = ["backend"]

  postgresql {
    connection_url = "postgresql://{{username}}:{{password}}@database-cluster-rw.database.svc.cluster.local:5432/app"
    username       = "vault"
    # Tylko na początek: `rotate-root` z README zmienia je na znane wyłącznie Vault.
    password_wo         = var.vault_database_password
    password_wo_version = 1
  }
}

resource "vault_database_secret_backend_static_role" "backend" {
  backend           = vault_mount.database.path
  db_name           = vault_database_secret_backend_connection.postgres.name
  name              = "backend"
  username          = "backend"
  rotation_schedule = var.database_rotation_schedule
}
