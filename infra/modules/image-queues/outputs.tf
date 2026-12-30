output "jobs_url" {
  description = "Adres kolejki zadań."
  value       = aws_sqs_queue.main["jobs"].url
}

output "results_url" {
  description = "Adres kolejki wyników."
  value       = aws_sqs_queue.main["results"].url
}

output "policy_arn" {
  description = "Polityka IAM z dostępem do obu kolejek."
  value       = aws_iam_policy.use.arn
}
