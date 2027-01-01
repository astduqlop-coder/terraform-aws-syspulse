# terraform-aws-syspulse

[![Terraform CI](https://github.com/astduqlop-coder/terraform-aws-syspulse/actions/workflows/terraform-ci.yml/badge.svg)](https://github.com/astduqlop-coder/terraform-aws-syspulse/actions/workflows/terraform-ci.yml)

Modular AWS infrastructure-as-code (`Terraform >= 1.9`, `hashicorp/aws ~> 5.0`) provisioning a Multi-AZ VPC, internet-facing Application Load Balancer, and Auto Scaling compute tier for the hardened [syspulse](https://github.com/astduqlop-coder/syspulse) container in `us-east-1`, aligned with AWS Solutions Architect Associate (`SAA-C03`) and AWS Academy Learner Lab constraints.

## Architecture

```mermaid
flowchart TD
    INET["Internet Clients"] -->|HTTP 80/tcp| IGW["Internet Gateway"]
    IGW --> ALB

    subgraph VPC["VPC 10.20.0.0/16 - us-east-1"]
        subgraph PUB["Public Subnets: 10.20.1.0/24, 10.20.2.0/24 - us-east-1a, us-east-1b"]
            ALB["Application Load Balancer - alb-sg"]
            NAT["Optional NAT Gateway - single_nat_gateway=true"]
        end

        subgraph PRIV["Private Subnets: 10.20.11.0/24, 10.20.12.0/24 - us-east-1a, us-east-1b"]
            ASG["Multi-AZ ASG: min=2, desired=2, max=4 - t3.micro AL2023 - app-sg"]
            APP["Hardened syspulse Container: read-only, cap-drop ALL, IMDSv2 hop_limit=1"]
            ASG --- APP
        end

        S3EP["Free S3 Gateway Endpoint: com.amazonaws.us-east-1.s3"]
        DNS["VPC DNS Resolver: 10.20.0.2/32"]

        ALB -->|SG-to-SG 8000/tcp| ASG
        ASG -->|443/tcp via private route| NAT
        ASG -->|Private S3 repo traffic| S3EP
        ASG -->|53/udp and 53/tcp| DNS
    end

    NAT -->|443/tcp egress when enabled| EXT["GHCR, AWS SSM and AL2023 Repos"]
```

## SAA-C03 Alignment

| Domain | Design Decisions Implemented | Key Terraform Configuration |
| :--- | :--- | :--- |
| **Resilience** | Multi-AZ ALB and ASG across `us-east-1a` and `us-east-1b`; ELB application-level health checks on `/health`; fast draining; rolling instance refresh; explicit NAT route dependency preventing EC2 boot race conditions when NAT is enabled; capacity headroom (`max_size = 4`) for scaling policies. | `min_size = 2`, `desired_capacity = 2`, `max_size = 4`, `health_check_type = "ELB"`, `health_check_grace_period = 300`, `deregistration_delay = 30`, `instance_refresh` (`Rolling`, `min_healthy_percentage = 50`), `private_nat_route_ids` precondition. |
| **Performance** | Dynamic latest Amazon Linux 2023 AMI resolution via SSM Parameter Store; `gp3` root EBS volumes (3,000 baseline IOPS); private S3 Gateway Endpoint for AL2023 DNF packages; VPC DNS pinned to `.2`. | `aws_ssm_parameter` (`/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64`), `20 GiB` `gp3`, `aws_vpc_endpoint.s3` (`Gateway`), `cidrhost(var.vpc_cidr, 2)/32`. |
| **Security** | Private subnets (`map_public_ip_on_launch = false`); strict SG-to-SG chaining (`alb-sg` -> `app-sg` on `8000/tcp`); zero SSH (`22/tcp`) ingress; IMDSv2 enforced with `hop_limit = 1`; encrypted EBS; invalid HTTP header dropping; container runtime hardening. | `aws_vpc_security_group_{ingress,egress}_rule`, `http_tokens = "required"`, `http_put_response_hop_limit = 1`, `encrypted = true`, `drop_invalid_header_fields = true`, `--read-only`, `--tmpfs /tmp:rw,noexec,nosuid,size=64m`, `--cap-drop ALL`, `--security-opt no-new-privileges:true`. |
| **Cost Optimization (FinOps)** | `$0.00/h` offline/network-only default with NAT disabled; single shared NAT Gateway mode when compute is deployed (saves ~50% vs per-AZ NAT; toggle `single_nat_gateway = false` for outbound scale-out AZ HA); free S3 Gateway Endpoint instead of Interface Endpoints; no WAF or NLB overhead. | `enable_nat_gateway = false` (default), `single_nat_gateway = true`, `t3.micro`, `aws_vpc_endpoint` (`Gateway`). |

### AWS Academy Learner Lab Decisions & Guardrails

- **IAM Boundary (`LabInstanceProfile`):** Zero `aws_iam_role`, `aws_iam_policy`, or `aws_iam_instance_profile` resources are created; EC2 instances attach the pre-existing `LabInstanceProfile` via `var.instance_profile_name`.
- **No SSH Bastion or Key Pairs:** `key_name` is omitted from the Launch Template and port `22/tcp` is never opened; host inspection uses AWS Systems Manager (`SSM`) over outbound `443/tcp`.
- **Safe Idle Default (`enable_nat_gateway = false`):** Keeps offline validation (`fmt` / `validate` / `tflint` / `trivy`) and `module.network`-only setups free of NAT Gateway defaults. A full root `terraform apply` deploys the ALB and ASG and requires `-var="enable_nat_gateway=true"` so private instances can pull `ghcr.io/astduqlop-coder/syspulse:latest` and register with SSM (when enabled, `private_nat_route_ids` orders NAT route creation before ASG launch).
- **Documented `trivy config` Exceptions (`modules/compute/main.tf`):** Four narrowly scoped `# trivy:ignore` annotations are justified in [ADR-002](docs/adr/0002-compute-alb-asg.md): `AVD-AWS-0053` (internet-facing ALB), `AVD-AWS-0054` (HTTP `80` listener due to no Learner Lab domain/ACM cert), `AVD-AWS-0104` (egress `443/tcp` to `0.0.0.0/0` for GHCR/SSM/AL2023 repos), and `AVD-AWS-0107` (ALB ingress `80/tcp` from `var.alb_ingress_cidrs`).

## Architecture Decision Records & Structure

- [ADR-001: Multi-AZ Base Network Topology with Optional NAT and S3 Gateway Endpoint](docs/adr/0001-network-foundation.md)
- [ADR-002: Multi-AZ ALB and Hardened Private Auto Scaling Compute Tier](docs/adr/0002-compute-alb-asg.md)

```text
.
├── .github/workflows/terraform-ci.yml   # fmt, validate, tflint, trivy (SHA-pinned actions)
├── docs/adr/
│   ├── 0001-network-foundation.md
│   └── 0002-compute-alb-asg.md
├── modules/
│   ├── network/                         # VPC, Multi-AZ subnets, IGW, RTs, S3 endpoint, optional NAT
│   └── compute/                         # ALB, TG, HTTP listener, SGs, LT, ASG, templates/user_data.sh.tftpl
├── main.tf
├── variables.tf
├── outputs.tf
├── locals.tf
├── providers.tf
├── versions.tf
└── terraform.tfvars.example
```

## Root Inputs & Outputs

### Inputs

| Name | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `aws_region` | `string` | `"us-east-1"` | AWS region where resources will be deployed. |
| `project_name` | `string` | `"syspulse"` | Project identifier used in resource naming and tagging. |
| `environment` | `string` | `"dev"` | Deployment environment (`dev`, `staging`, or `prod`). |
| `vpc_cidr` | `string` | `"10.20.0.0/16"` | IPv4 CIDR block for the VPC. |
| `availability_zones` | `list(string)` | `["us-east-1a", "us-east-1b"]` | Availability Zones for Multi-AZ subnet placement (minimum 2). |
| `public_subnet_cidrs` | `list(string)` | `["10.20.1.0/24", "10.20.2.0/24"]` | Public subnet CIDRs aligned 1:1 with `availability_zones`. |
| `private_subnet_cidrs` | `list(string)` | `["10.20.11.0/24", "10.20.12.0/24"]` | Private subnet CIDRs aligned 1:1 with `availability_zones`. |
| `enable_nat_gateway` | `bool` | `false` | Provisions NAT Gateway(s) for private subnet internet egress. |
| `single_nat_gateway` | `bool` | `true` | Uses one shared NAT Gateway instead of one per AZ when NAT is enabled. |
| `alb_ingress_cidrs` | `list(string)` | `["0.0.0.0/0"]` | IPv4 CIDRs permitted to reach the ALB on HTTP port `80`. |
| `app_port` | `number` | `8000` | TCP port exposed by the SysPulse container and target group. |
| `app_image` | `string` | `"ghcr.io/astduqlop-coder/syspulse:latest"` | OCI container image reference for SysPulse. |
| `instance_type` | `string` | `"t3.micro"` | EC2 instance type for Auto Scaling Group nodes. |
| `instance_profile_name` | `string` | `"LabInstanceProfile"` | Pre-existing IAM instance profile attached to EC2 instances. |
| `asg_min_size` | `number` | `2` | Minimum EC2 instances in the Auto Scaling Group. |
| `asg_desired_capacity` | `number` | `2` | Desired EC2 instances in the Auto Scaling Group. |
| `asg_max_size` | `number` | `4` | Maximum EC2 instances in the Auto Scaling Group. |

### Outputs

| Name | Description |
| :--- | :--- |
| `vpc_id` | ID of the SysPulse VPC. |
| `vpc_cidr_block` | CIDR block of the SysPulse VPC. |
| `public_subnet_ids` | List of public subnet IDs. |
| `private_subnet_ids` | List of private subnet IDs. |
| `public_route_table_id` | ID of the public route table. |
| `private_route_table_ids` | List of private route table IDs (one per AZ). |
| `nat_gateway_ids` | List of provisioned NAT Gateway IDs (empty when disabled). |
| `s3_vpc_endpoint_id` | ID of the S3 Gateway VPC Endpoint. |
| `alb_dns_name` | DNS name of the Application Load Balancer. |
| `alb_url` | HTTP URL of the Application Load Balancer. |
| `asg_name` | Name of the Auto Scaling Group. |
| `target_group_arn` | ARN of the ALB Target Group. |
| `sg_alb_id` | ID of the ALB security group. |
| `sg_app_id` | ID of the application EC2 security group. |

## Reproducible Runbook

### 1. Prerequisites

- `terraform >= 1.9`
- `tflint`
- `trivy`
- `aws` CLI v2 configured with active AWS Academy Learner Lab credentials (`us-east-1`)

### 2. Offline Static Validation (Zero Cost)

```bash
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
tflint --init && tflint --recursive
trivy config --severity CRITICAL,HIGH --exit-code 1 .
```

### 3. Temporary Learner Lab Deployment

```bash
terraform init
terraform plan -var="enable_nat_gateway=true"
terraform apply -var="enable_nat_gateway=true"
```

### 4. Post-Deployment Verification

Wait ~1–2 minutes after `terraform apply` for AL2023 `user_data` (`dnf install` + `docker pull`) to complete, then verify target health, Multi-AZ distribution, and SSM registration:

```bash
TG_ARN="$(terraform output -raw target_group_arn)"
ALB_URL="$(terraform output -raw alb_url)"

# Wait until both Multi-AZ targets report healthy
aws elbv2 describe-target-health \
  --target-group-arn "${TG_ARN}" \
  --query "TargetHealthDescriptions[*].[Target.Id,TargetHealth.State]" \
  --output table

# Verify ALB health endpoint
curl -fsS "${ALB_URL}/health"

# Verify Multi-AZ load balancing across instance-id and availability-zone labels
for i in $(seq 1 6); do
  curl -fsS "${ALB_URL}/api/metrics" | grep -o '"node_label":"[^"]*"'
done

# Verify SSM Fleet Manager registration (no SSH required)
aws ssm describe-instance-information \
  --query "InstanceInformationList[*].[InstanceId,PingStatus,PlatformName]" \
  --output table
```

### 5. Mandatory FinOps Teardown

Always destroy temporary lab infrastructure at the end of a session to avoid NAT Gateway, ALB, and EC2 charges:

```bash
terraform destroy -var="enable_nat_gateway=true"
```

## Related Ecosystem Repositories

- [`astduqlop-coder/syspulse`](https://github.com/astduqlop-coder/syspulse) — Container-hardened FastAPI host telemetry application, `Dockerfile`, and GHCR CI/CD pipeline.
- [`astduqlop-coder/devops-lab`](https://github.com/astduqlop-coder/devops-lab) — Multi-distro Ansible automation (`Ubuntu 26.04.1` and `Rocky Linux 10.3`) and overall lab state tracking.
