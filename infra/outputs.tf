output "bucket_name" {
  description = "Nazwa utworzonego bucketa."
  value       = module.s3.bucket_name
}

output "bucket_arn" {
  description = "ARN bucketa. We Floci to lokalna atrapa."
  value       = module.s3.bucket_arn
}

output "image_jobs_queue_url" {
  description = "Kolejka zadań dla workera zdjęć."
  value       = module.image_queues.jobs_url
}

output "image_results_queue_url" {
  description = "Kolejka z odpowiedziami workera."
  value       = module.image_queues.results_url
}

output "image_queues_policy_arn" {
  description = "Polityka IAM z dostępem do kolejek, dla backendu i workera."
  value       = module.image_queues.policy_arn
}

output "environment" {
  description = "Środowisko użyte przy tym apply."
  value       = var.environment
}

output "cluster_name" {
  description = "Nazwa klastra EKS. Null, gdy enable_eks = false."
  value       = one(module.eks[*].cluster_name)
}

output "cluster_endpoint" {
  description = "Adres API klastra."
  value       = one(module.eks[*].cluster_endpoint)
}

output "api_gateway_invoke_url" {
  description = "Adres stage API Gateway."
  value       = one(module.api_gateway[*].invoke_url)
}

output "api_gateway_local_url" {
  description = "Wywołanie REST API przez ścieżkę Floci. Null poza lokalnym endpointem."
  value = var.enable_api_gateway && var.aws_s3_endpoint != null ? join("/", [
    trimsuffix(var.aws_s3_endpoint, "/"),
    "restapis",
    one(module.api_gateway[*].rest_api_id),
    one(module.api_gateway[*].stage_name),
    "_user_request_",
  ]) : null
}

output "api_gateway_domain_url" {
  description = "Krótki adres bramy. Na local port Floci, poza nim HTTPS. Null bez domeny."
  value = var.enable_api_gateway && var.api_gateway_domain_name != null ? (
    var.aws_s3_endpoint != null ? "http://${var.api_gateway_domain_name}:4566" : "https://${var.api_gateway_domain_name}"
  ) : null
}

output "url" {
  description = "Publiczny adres aplikacji za CloudFront i WAF. Null, gdy enable_edge = false."
  value       = one(module.edge[*].url)
}

output "cloudfront_domain" {
  description = "Adres CloudFront, na który ma wskazywać domena. Null, gdy enable_edge = false."
  value       = one(module.edge[*].cloudfront_domain)
}

output "origin_secret" {
  description = "Wartość nagłówka X-Origin-Verify, bez którego serwer ma odrzucać żądania."
  value       = one(module.edge[*].origin_secret)
  sensitive   = true
}

output "update_kubeconfig" {
  description = "Podpina kubectl. We Floci klucz test/test nie przejdzie webhooka klastra."
  value = var.enable_eks ? join(" ", compact([
    "aws eks update-kubeconfig",
    "--name ${one(module.eks[*].cluster_name)}",
    "--region ${var.aws_region}",
    var.aws_s3_endpoint == null ? null : "--endpoint-url ${var.aws_s3_endpoint}",
  ])) : null
}

output "recordings_bucket_name" {
  description = "Bucket na nagrania. Null, gdy enable_recordings = false."
  value       = one(module.recordings[*].bucket_name)
}

output "recordings_configuration_arn" {
  description = "ARN konfiguracji nagrywania dla backendu."
  value       = one(module.recordings[*].configuration_arn)
}

output "recordings_url" {
  description = "Adres CloudFront z nagraniami."
  value       = one(module.recordings[*].url)
}

output "recordings_read_policy_arn" {
  description = "Polityka IAM z odczytem nagrań dla backendu."
  value       = one(module.recordings[*].read_policy_arn)
}
