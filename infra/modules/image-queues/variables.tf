variable "name" {
  description = "Początek nazw kolejek."
  type        = string
}

variable "visibility_timeout_seconds" {
  description = "Czas na obsłużenie jednej wiadomości. Największe zdjęcie zajmuje workerowi kilka sekund."
  type        = number
  default     = 60
}

variable "project" {
  description = "Tag projektu."
  type        = string
}

variable "environment" {
  description = "Tag środowiska."
  type        = string
}
