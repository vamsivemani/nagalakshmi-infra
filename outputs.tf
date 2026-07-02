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

output "sqs_queue_url" {
  value = aws_sqs_queue.this.url
}

output "sqs_queue_arn" {
  value = aws_sqs_queue.this.arn
}

output "rds_endpoint" {
  value = aws_db_instance.this.endpoint
}
