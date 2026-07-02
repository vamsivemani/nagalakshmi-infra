# nagalakshmi-infra

Terraform template for AWS infra: VPC, S3 bucket, Lambda function, SQS queue, and RDS Postgres.

## Usage

```bash
terraform init
terraform plan
terraform apply
```

Override defaults via `-var` or a `terraform.tfvars` file (see `variables.tf`: `aws_region`, `project_name`, `vpc_cidr`, `public_subnet_cidrs`, `db_instance_class`, `db_allocated_storage`, `db_name`, `db_username`).

`db_password` is required and has no default — set it via `-var db_password=...` or in a `.tfvars` file (already gitignored). A plain password variable is used instead of AWS-managed Secrets Manager to avoid the Secrets Manager service cost, so the RDS instance stays within the AWS Free Tier for its first 12 months.

The RDS instance is currently `publicly_accessible = true` with the security group open on 5432 for easy access — tighten this before using with real data.
