locals {
  tags = {
    Project     = var.project
    Environment = var.environment
  }

  # Zadania dla workera i jego odpowiedzi dla backendu.
  queues = toset(["jobs", "results"])
}

resource "aws_sqs_queue" "main" {
  for_each = local.queues

  name = "${var.name}-image-${each.key}"
  tags = local.tags

  # Tyle czasu ma odbiorca. Potem wiadomość dostaje ktoś inny.
  visibility_timeout_seconds = var.visibility_timeout_seconds
  # Domyślne odpytywanie bez czekania kosztuje więcej żądań.
  receive_wait_time_seconds = 20

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.failed[each.key].arn
    maxReceiveCount     = 5
  })
}

# Wiadomości, które nie udały się pięć razy. Nikt ich nie czyta: zostają do sprawdzenia.
resource "aws_sqs_queue" "failed" {
  for_each = local.queues

  name                      = "${var.name}-image-${each.key}-failed"
  message_retention_seconds = 14 * 24 * 60 * 60
  tags                      = local.tags
}

data "aws_iam_policy_document" "use" {
  statement {
    actions   = ["sqs:DeleteMessage", "sqs:ReceiveMessage", "sqs:SendMessage"]
    resources = [for queue in aws_sqs_queue.main : queue.arn]
  }
}

resource "aws_iam_policy" "use" {
  name   = "${var.name}-image-queues"
  policy = data.aws_iam_policy_document.use.json
  tags   = local.tags
}
