# Engineering Standards — terraform-aws-syspulse

- Target: AWS Solutions Architect Associate (SAA-C03) portfolio project running on AWS Academy Learner Lab (`us-east-1`).
- Terraform >= 1.9, AWS provider ~> 5.0; keep `.terraform.lock.hcl` committed and NEVER commit `*.tfstate*`, `*.tfplan`, `*.tfvars` (except `*.tfvars.example`), or `.pem` files.
- IAM constraint: NEVER create custom `aws_iam_role`, `aws_iam_policy`, or `aws_iam_instance_profile` resources; reference pre-existing `LabRole` / `LabInstanceProfile` via data sources or variables.
- Security defaults:
  - Enforce IMDSv2 (`http_tokens = "required"`) on all EC2 Launch Templates.
  - Encrypt all EBS volumes and S3 buckets; block S3 public access.
  - Chain Security Groups by SG-to-SG reference (never widen CIDRs); NEVER allow `0.0.0.0/0` on port `22/tcp`.
  - Keep container hardening on EC2 user-data (`--read-only`, `--tmpfs /tmp`, `--cap-drop ALL`, `--security-opt no-new-privileges:true`, non-root image).
- Tagging: apply consistent `default_tags` (`Project`, `Environment`, `ManagedBy`) at provider level.
- FinOps: parameterize paid components (`enable_nat_gateway`, instance type, ASG capacities) so lab sessions can be validated and cleanly destroyed.
- Code quality: every change must pass `terraform fmt -check -recursive`, `terraform validate`, `tflint --recursive`, and `trivy config --severity CRITICAL,HIGH --exit-code 1 .`.
