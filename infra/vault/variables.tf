variable "grafana_password_version" {
  description = "Zwiększenie o 1 losuje nowe hasło Grafany."
  type        = number
  default     = 1
}

variable "database_rotation_schedule" {
  description = "Kiedy zmienia się hasło bazy, w UTC. Backend się wtedy restartuje. Do prób: */2 * * * *."
  type        = string
  default     = "0 3 * * 1"
}

variable "vault_database_password" {
  description = "Początkowe hasło konta `vault` w PostgreSQL. Potrzebne tylko przy pierwszym apply."
  type        = string
  default     = null
  ephemeral   = true
}
