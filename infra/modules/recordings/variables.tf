variable "name" {
  description = "Nazwa konfiguracji i dystrybucji oraz prefiks nazwy bucketa."
  type        = string
}

variable "retention_days" {
  description = "Po ilu dniach S3 kasuje nagranie."
  type        = number
}

variable "reconnect_window_seconds" {
  description = "Przerwa w nadawaniu, po której IVS zaczyna nowe nagranie. Ma odpowiadać RECONNECT_TIME_MS w backendzie."
  type        = number
  default     = 30
}

variable "force_destroy" {
  description = "Kasuje bucket razem z nagraniami."
  type        = bool
}

variable "project" {
  description = "Tag projektu."
  type        = string
}

variable "environment" {
  description = "Tag środowiska."
  type        = string
}
