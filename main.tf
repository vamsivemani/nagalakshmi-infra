terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ---------- vpc ----------

data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

resource "aws_subnet" "public" {
  count                   = length(var.public_subnet_cidrs)
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-public-${count.index}"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ---------- s3 ----------

resource "aws_s3_bucket" "this" {
  bucket = "${var.project_name}-${data.aws_caller_identity.current.account_id}"

  tags = {
    Name = "${var.project_name}-bucket"
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_caller_identity" "current" {}

# ---------- lambda ----------
# Deployment package is built from the nagalakshmi-api repo (FastAPI app +
# Linux-compatible wheels + Mangum ASGI adapter) and copied in as
# build/lambda-app.zip. See nagalakshmi-api/app/lambda_handler.py.

resource "aws_iam_role" "lambda_exec" {
  name = "${var.project_name}-lambda-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "this" {
  function_name    = "${var.project_name}-fn"
  role             = aws_iam_role.lambda_exec.arn
  handler          = "app.lambda_handler.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 256
  filename         = "${path.module}/build/lambda-app.zip"
  source_code_hash = filebase64sha256("${path.module}/build/lambda-app.zip")

  environment {
    variables = {
      BUCKET_NAME = aws_s3_bucket.this.bucket
    }
  }

  tags = {
    Name = "${var.project_name}-fn"
  }
}

# ---------- api gateway ----------

resource "aws_apigatewayv2_api" "this" {
  name          = "${var.project_name}-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.this.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# ---------- sqs ----------
# Single queue for all Zoho webhook traffic (customer + order events).
# Nothing currently consumes it - messages just accumulate until a
# consumer is added.

resource "aws_sqs_queue" "zoho" {
  name = "${var.project_name}-zoho-queue"

  tags = {
    Name = "${var.project_name}-zoho-queue"
  }
}

# ---------- webhook router lambda ----------
# API Gateway -> Lambda: Zoho posts here with an "entity" header
# (var.zoho_entity_header, e.g. "customers"/"orders") and an "action"
# header (var.zoho_action_header, e.g. "create"/"update"/"delete"). This
# Lambda validates the entity header and forwards the body to the queue;
# operation/entity are embedded in the message body and also attached as
# SQS message attributes.

data "archive_file" "webhook_router" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/webhook_router"
  output_path = "${path.module}/build/webhook-router.zip"
}

resource "aws_iam_role" "webhook_router_exec" {
  name = "${var.project_name}-webhook-router-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "webhook_router_basic" {
  role       = aws_iam_role.webhook_router_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "webhook_router_sqs_send" {
  name = "${var.project_name}-webhook-router-sqs-send"
  role = aws_iam_role.webhook_router_exec.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.zoho.arn
    }]
  })
}

resource "aws_lambda_function" "webhook_router" {
  function_name    = "${var.project_name}-zoho-sync-push"
  role             = aws_iam_role.webhook_router_exec.arn
  handler          = "index.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128
  filename         = data.archive_file.webhook_router.output_path
  source_code_hash = data.archive_file.webhook_router.output_base64sha256

  environment {
    variables = {
      ENTITY_HEADER  = var.zoho_entity_header
      ACTION_HEADER  = var.zoho_action_header
      CUSTOMER_VALUE = var.zoho_customer_entity_value
      ORDER_VALUE    = var.zoho_order_entity_value
      QUEUE_URL      = aws_sqs_queue.zoho.url
    }
  }

  tags = {
    Name = "${var.project_name}-zoho-sync-push"
  }
}

resource "aws_apigatewayv2_integration" "webhook_router" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.webhook_router.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "zoho_webhook" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "POST ${var.zoho_webhook_path}"
  target    = "integrations/${aws_apigatewayv2_integration.webhook_router.id}"
}

resource "aws_lambda_permission" "apigw_webhook_router" {
  statement_id  = "AllowAPIGatewayInvokeWebhookRouter"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.webhook_router.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# ---------- standalone service lambdas ----------
# Bare Lambda functions with no trigger wired up yet - not invoked by
# anything in this config, reserved for future use.

data "archive_file" "customers_services" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/customers_services"
  output_path = "${path.module}/build/customers-services.zip"
}

resource "aws_iam_role" "customers_services_exec" {
  name = "${var.project_name}-customers-services-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "customers_services_basic" {
  role       = aws_iam_role.customers_services_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "customers_services" {
  function_name    = "${var.project_name}-customers-services"
  role             = aws_iam_role.customers_services_exec.arn
  handler          = "index.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128
  filename         = data.archive_file.customers_services.output_path
  source_code_hash = data.archive_file.customers_services.output_base64sha256

  tags = {
    Name = "${var.project_name}-customers-services"
  }
}

data "archive_file" "orders_services" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/orders_services"
  output_path = "${path.module}/build/orders-services.zip"
}

resource "aws_iam_role" "orders_services_exec" {
  name = "${var.project_name}-orders-services-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "orders_services_basic" {
  role       = aws_iam_role.orders_services_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "orders_services" {
  function_name    = "${var.project_name}-orders-services"
  role             = aws_iam_role.orders_services_exec.arn
  handler          = "index.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128
  filename         = data.archive_file.orders_services.output_path
  source_code_hash = data.archive_file.orders_services.output_base64sha256

  tags = {
    Name = "${var.project_name}-orders-services"
  }
}

data "archive_file" "auth_services" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/auth_services"
  output_path = "${path.module}/build/auth-services.zip"
}

resource "aws_iam_role" "auth_services_exec" {
  name = "${var.project_name}-auth-services-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "auth_services_basic" {
  role       = aws_iam_role.auth_services_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "auth_services" {
  function_name    = "${var.project_name}-auth-services"
  role             = aws_iam_role.auth_services_exec.arn
  handler          = "index.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128
  filename         = data.archive_file.auth_services.output_path
  source_code_hash = data.archive_file.auth_services.output_base64sha256

  tags = {
    Name = "${var.project_name}-auth-services"
  }
}

data "archive_file" "placeholder" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/placeholder"
  output_path = "${path.module}/build/placeholder.zip"
}

resource "aws_iam_role" "placeholder_exec" {
  name = "${var.project_name}-placeholder-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "placeholder_basic" {
  role       = aws_iam_role.placeholder_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "placeholder" {
  function_name    = "${var.project_name}-placeholder"
  role             = aws_iam_role.placeholder_exec.arn
  handler          = "index.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128
  filename         = data.archive_file.placeholder.output_path
  source_code_hash = data.archive_file.placeholder.output_base64sha256

  tags = {
    Name = "${var.project_name}-placeholder"
  }
}

# zoho-sync-service (pull from queue) - polls nagalakshmi-zoho-queue via
# an event source mapping; this is the only new lambda here with a live
# trigger, since consuming the queue is its whole purpose.

data "archive_file" "zoho_sync_pull" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/zoho_sync_pull"
  output_path = "${path.module}/build/zoho-sync-pull.zip"
}

resource "aws_iam_role" "zoho_sync_pull_exec" {
  name = "${var.project_name}-zoho-sync-pull-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "zoho_sync_pull_basic" {
  role       = aws_iam_role.zoho_sync_pull_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "zoho_sync_pull_sqs" {
  name = "${var.project_name}-zoho-sync-pull-sqs"
  role = aws_iam_role.zoho_sync_pull_exec.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "sqs:ReceiveMessage",
        "sqs:DeleteMessage",
        "sqs:GetQueueAttributes"
      ]
      Resource = aws_sqs_queue.zoho.arn
    }]
  })
}

resource "aws_lambda_function" "zoho_sync_pull" {
  function_name    = "${var.project_name}-zoho-sync-pull"
  role             = aws_iam_role.zoho_sync_pull_exec.arn
  handler          = "index.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128
  filename         = data.archive_file.zoho_sync_pull.output_path
  source_code_hash = data.archive_file.zoho_sync_pull.output_base64sha256

  tags = {
    Name = "${var.project_name}-zoho-sync-pull"
  }
}

resource "aws_lambda_event_source_mapping" "zoho_sync_pull" {
  event_source_arn = aws_sqs_queue.zoho.arn
  function_name    = aws_lambda_function.zoho_sync_pull.arn
  batch_size       = 10

  depends_on = [aws_iam_role_policy.zoho_sync_pull_sqs]
}

# ---------- rds (postgres) ----------

resource "aws_db_subnet_group" "this" {
  name       = "${var.project_name}-db-subnet-group"
  subnet_ids = aws_subnet.public[*].id

  tags = {
    Name = "${var.project_name}-db-subnet-group"
  }
}

resource "aws_security_group" "rds" {
  name        = "${var.project_name}-rds-sg"
  description = "Allow Postgres access"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "Postgres"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-rds-sg"
  }
}

resource "aws_db_instance" "this" {
  identifier        = "${var.project_name}-db"
  engine            = "postgres"
  instance_class    = var.db_instance_class
  allocated_storage = var.db_allocated_storage
  storage_type      = "gp3"

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  publicly_accessible = true
  multi_az            = false
  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name = "${var.project_name}-db"
  }
}
