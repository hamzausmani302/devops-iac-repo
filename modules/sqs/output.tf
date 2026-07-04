output "sqs_queue_url" {
  description = "The URL of the created SQS queue"
  value       = aws_sqs_queue.queue.url
}

output "name" {
  description = "The name of the created SQS queue"
  value       = aws_sqs_queue.queue.name
}
output "queue_arn" {
  description = "The ARN of the created SQS queue"
  value       = aws_sqs_queue.queue.arn
}