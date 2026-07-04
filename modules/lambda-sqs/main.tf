# if source sqs queue arn is provieded, create a mapping for the queue

# if the destination sqs queue is provieded, create a mapping for the destination queue or destination as well

# if none are provided, create a lambda function instead.
locals {
  function_name        = var.function_name
  function_description = var.description
  handler = var.handler
  runtime = var.lambda_runtime
  source_lambda_path = var.source_path
  tags = merge(
    {
      Name = var.function_name
      CreatedBy = "Terraform"
    },
    var.tags
  )

  source_event_enabled = var.source_queue_enabled
  source_event_arn = var.source_sqs_queue_arn

  destination_event_enabled = var.destination_queue_enabled
  destination_event_arn = var.destination_sqs_queue_arn

  create_role = var.lambda_execution_role_arn == "" ? true : false
  lambda_role = var.lambda_execution_role_arn != "" ?  var.lambda_execution_role_arn : ""
  additional_policy_arns = var.additional_policy_arns # Create a policy outside and assign here, but create_role should be enabled
}



module "lambda_function" {
  source = "terraform-aws-modules/lambda/aws"

  function_name = local.function_name
  description   = local.function_description
  handler       = local.handler
  runtime       = local.runtime

  source_path = local.source_lambda_path
  create_role = local.create_role
  lambda_role = local.lambda_role
  
  tags = local.tags
  attach_policies = local.create_role
  policies = local.create_role ? local.additional_policy_arns : []
  number_of_policies = local.create_role ? length(local.additional_policy_arns): 0
}

resource "aws_lambda_event_source_mapping" "example" {
  count            = local.source_event_enabled ? 1 : 0
  event_source_arn = var.source_sqs_queue_arn
  function_name    = module.lambda_function.lambda_function_name
  batch_size       = 10

  scaling_config {
    maximum_concurrency = 100
  }
}

resource "aws_lambda_function_event_invoke_config" "example" {
  count = local.destination_event_enabled ? 1 : 0
  function_name = module.lambda_function.lambda_function_name

  destination_config {
    on_success {
      destination = local.destination_event_arn
    }
  }
}


