variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name prefix used for all resources"
  type        = string
  default     = "nagalakshmi"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "RDS allocated storage in GB"
  type        = number
  default     = 20
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "nagalakshmi"
}

variable "db_username" {
  description = "Master username for the RDS instance"
  type        = string
  default     = "nagalakshmi_admin"
}

variable "db_password" {
  description = "Master password for the RDS instance (set via -var or a .tfvars file, do not commit)"
  type        = string
  sensitive   = true
}

variable "zoho_webhook_path" {
  description = "API Gateway path that Zoho webhooks POST to (routed to the webhook-router Lambda)"
  type        = string
  default     = "/webhooks/zoho"
}

variable "zoho_entity_header" {
  description = "HTTP header Zoho sends indicating which entity (customers/orders) the payload is for; matching is case-insensitive"
  type        = string
  default     = "entity"
}

variable "zoho_customer_entity_value" {
  description = "Value of zoho_entity_header that routes the payload to the customer queue (case-insensitive)"
  type        = string
  default     = "customers"
}

variable "zoho_order_entity_value" {
  description = "Value of zoho_entity_header that routes the payload to the order queue (case-insensitive)"
  type        = string
  default     = "orders"
}

variable "zoho_action_header" {
  description = "HTTP header Zoho sends with the action (create/update/delete); passed through as an SQS message attribute, not used for routing"
  type        = string
  default     = "action"
}
