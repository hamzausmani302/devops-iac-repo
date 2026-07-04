output "function_arn" {
    description = "the ARN of the lambda function created"
    value       = module.lambda_function.lambda_function_arn
}

output "function_name" {
    description = "the name of the lambda function created"
    value       = module.lambda_function.lambda_function_name
}

output "function_invoke_arn" {
    description = "the invoke ARN of the lambda function created"
    value       = module.lambda_function.lambda_function_invoke_arn
}

output "local_filename" {
    description = "the name of the zip file used"
    value       = module.lambda_function.local_filename
}


