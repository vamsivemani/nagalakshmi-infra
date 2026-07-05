output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "bucket_name" {
  value = aws_s3_bucket.this.bucket
}

output "lambda_function_name" {
  value = aws_lambda_function.this.function_name
}

output "api_endpoint" {
  value = aws_apigatewayv2_stage.default.invoke_url
}

output "zoho_webhook_url" {
  value = "${aws_apigatewayv2_stage.default.invoke_url}${trimprefix(var.zoho_webhook_path, "/")}"
}

output "zoho_queue_url" {
  value = aws_sqs_queue.zoho.url
}

output "zoho_queue_arn" {
  value = aws_sqs_queue.zoho.arn
}

output "webhook_router_function_name" {
  value = aws_lambda_function.webhook_router.function_name
}

output "customers_services_function_name" {
  value = aws_lambda_function.customers_services.function_name
}

output "orders_services_function_name" {
  value = aws_lambda_function.orders_services.function_name
}

output "auth_services_function_name" {
  value = aws_lambda_function.auth_services.function_name
}

output "zoho_sync_pull_function_name" {
  value = aws_lambda_function.zoho_sync_pull.function_name
}

output "placeholder_function_name" {
  value = aws_lambda_function.placeholder.function_name
}

output "rds_endpoint" {
  value = aws_db_instance.this.endpoint
}
