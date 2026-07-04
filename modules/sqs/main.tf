locals {
    name = var.queue_name
    delay_seconds = var.delay_seconds
    max_message_size = var.max_message_size
    message_retention_seconds = var.message_retention_seconds
    receive_wait_time_seconds = var.receive_wait_time_seconds
    dlq_arn = var.dlq_arn
    tags = merge(
        {
            Name = var.queue_name
        },
        var.tags
    )
}

resource "aws_sqs_queue" "queue" {
    name                      = local.name
    delay_seconds             = local.delay_seconds
    max_message_size          = local.max_message_size
    message_retention_seconds = local.message_retention_seconds
    receive_wait_time_seconds = local.receive_wait_time_seconds
    redrive_policy = local.dlq_arn != "" ? jsonencode({
        deadLetterTargetArn = local.dlq_arn
        maxReceiveCount     = 4
    }) : null

    tags = {
        Environment = "production"
    }
}