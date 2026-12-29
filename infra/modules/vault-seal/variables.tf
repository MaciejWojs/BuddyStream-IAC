variable "name" {
  description = "Nazwa klastra. Z niej powstaje alias klucza."
  type        = string
}

variable "project" {
  description = "Tag projektu."
  type        = string
}

variable "environment" {
  description = "Tag środowiska."
  type        = string
}
