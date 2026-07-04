variable "function_name" {
  description = "The name of the Lambda function"
  type        = string
}

variable "source_queue_enabled" {
  type = bool
  description = "Whether to enable the source SQS queue event source"
  default = false
}
variable "source_sqs_queue_arn" {
  description = "The ARN of the source SQS queue"
  type        = string
  default     = ""
}
variable "destination_queue_enabled" {
  type = bool
  description = "Whether to enable the destination SQS queue event source"
  default = false
}

variable "destination_sqs_queue_arn" {
  description = "The ARN of the destination SQS queue"
  type        = string
  default     = ""
}
variable "description" {
  description = "Description of the Lambda function"
  type        = string
}

variable "lambda_runtime" {
  description = "The runtime of the Lambda function"
  type        = string
}

variable "source_path" {
  type = string
  description = "Path to the Lambda function source code"
  default = ""
}

variable "handler" {
  description = "The function within your code that Lambda calls to begin execution"
  type        = string
}

variable "env_vars" {
    type = map(string)    
    description = "A map of environment variables to pass to the Lambda function"
}

variable "tags" {
  description = "A map of tags to assign to the Lambda function"
  type        = map(string)
  default     = {}
}

variable "lambda_execution_role_arn" {
  description = "The ARN of the IAM role that Lambda assumes when it executes your function"
  type        = string
  default     = ""
}

variable "additional_policy_arns" {
  type = list(string)
  description = "A list of additional IAM policy ARNs to attach to the Lambda function"
  default = []
}
