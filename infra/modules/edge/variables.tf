variable "name" {
  description = "Nazwa dystrybucji i web ACL."
  type        = string
}

variable "server_url" {
  description = "Adres serwera z frontendem i backendem. Musi mieć nazwę domenową, bo CloudFront nie przyjmuje adresu IP."
  type        = string

  validation {
    condition     = can(regex("^https?://[^/:]*[a-z][^/:]*$", var.server_url))
    error_message = "server_url to http:// albo https:// i nazwa domenowa, bez portu i ścieżki."
  }
}

variable "domain_name" {
  description = "Domena aplikacji, z certyfikatem z `infra/domain`. Puste = adres CloudFront."
  type        = string
  default     = null
}

variable "api_invoke_url" {
  description = "Adres stage API Gateway."
  type        = string
}

variable "assets_bucket" {
  description = "Bucket ze zdjęciami i dźwiękami."
  type = object({
    arn         = string
    domain_name = string
    name        = string
  })
}

variable "rate_limit" {
  description = "Limit żądań do API z jednego adresu na 5 minut."
  type        = number
  default     = 2000
}

variable "register_limit" {
  description = "Limit prób założenia konta z jednego adresu na 5 minut. Najmniej 10, mniej nie przyjmuje WAF."
  type        = number
  default     = 10
}

variable "project" {
  description = "Tag projektu."
  type        = string
}

variable "environment" {
  description = "Tag środowiska."
  type        = string
}
