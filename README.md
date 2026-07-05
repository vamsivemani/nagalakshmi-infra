# nagalakshmi-infra

Terraform template for AWS infra: VPC, S3 bucket, Lambda function, SQS queue, and RDS Postgres.

## Zoho webhook routing

`POST {zoho_webhook_url}` (API Gateway) invokes the `webhook-router` Lambda
(`lambda/webhook_router/index.py`). Zoho sends two headers with every
request:

- `entity` (default header name, `zoho_entity_header`) - which module the
  payload is for. Must be `customers` (`zoho_customer_entity_value`) or
  `orders` (`zoho_order_entity_value`), case-insensitive, or the Lambda
  returns HTTP 400 without enqueuing anything.
- `action` (default header name, `zoho_action_header`) - `create`/`update`/
  `delete`. Does not affect validation.

Both values are embedded in the SQS message body as
`{"operation": ..., "entity": ..., "data": <original Zoho payload>}`, and
also attached as the `ZohoEntity`/`ZohoAction` message attributes. Every
valid request lands on the single `zoho_queue_url` queue - there is
currently no consumer wired up, so messages just accumulate until one is
added.

Configure the header names/values Zoho actually sends via
`zoho_entity_header`, `zoho_customer_entity_value`, `zoho_order_entity_value`,
`zoho_action_header` in `variables.tf`.

## Usage

```bash
terraform init
terraform plan
terraform apply
```

Override defaults via `-var` or a `terraform.tfvars` file (see `variables.tf`: `aws_region`, `project_name`, `vpc_cidr`, `public_subnet_cidrs`, `db_instance_class`, `db_allocated_storage`, `db_name`, `db_username`, `zoho_entity_header`, `zoho_customer_entity_value`, `zoho_order_entity_value`, `zoho_action_header`).

`db_password` is required and has no default — set it via `-var db_password=...` or in a `.tfvars` file (already gitignored). A plain password variable is used instead of AWS-managed Secrets Manager to avoid the Secrets Manager service cost, so the RDS instance stays within the AWS Free Tier for its first 12 months.

The RDS instance is currently `publicly_accessible = true` with the security group open on 5432 for easy access — tighten this before using with real data.
