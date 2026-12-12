# ADR-002: Multi-AZ ALB and Hardened Private Auto Scaling Compute Tier

- **Status:** Accepted
- **Date:** 2026-12-12
- **Scope:** `modules/compute` and root wiring (`terraform-aws-syspulse`)

## Context
Building on the Multi-AZ VPC foundation in `ADR-001`, the `syspulse` service requires a highly available, self-healing compute tier in `us-east-1` that runs the containerized application from `ghcr.io` under AWS Academy Learner Lab constraints (pre-existing `LabInstanceProfile`, no custom IAM role creation, no custom public domain/ACM certificate, tight FinOps budget, and strict static checks via `tflint` and `trivy config`).

## Decision
- **Ingress & Load Balancing (`aws_lb`, `aws_lb_target_group`, `aws_lb_listener`):**
  - Deploy an internet-facing Application Load Balancer across `public_subnet_ids` (2 AZs) with `drop_invalid_header_fields = true` and `enable_deletion_protection = false` for clean lab teardown.
  - Expose an HTTP port `80` listener forwarding to an `instance` target group on `var.app_port` (`8000`) with `deregistration_delay = 30` and active `/health` checks (HTTP `200`, `interval = 30`, `timeout = 5`, `healthy_threshold = 2`, `unhealthy_threshold = 3`).
- **SG-to-SG Isolation & Scoped Egress:**
  - Separate `alb-sg` (inbound TCP `80` from `var.alb_ingress_cidrs`, outbound `var.app_port` solely to `app-sg`) from `app-sg` (inbound `var.app_port` solely from `alb-sg`, zero SSH/public ingress).
  - Restrict `app-sg` egress to TCP `443` (GHCR image pulls, SSM endpoints, AL2023 repositories) and UDP/TCP `53` strictly to the VPC `AmazonProvidedDNS` resolver (`cidrhost(var.vpc_cidr, 2)/32`).
- **Hardened Launch Template & Bootstrap (`aws_launch_template`, `user_data.sh.tftpl`):**
  - Resolve the latest Amazon Linux 2023 AMI dynamically via SSM Parameter Store (`/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64`).
  - Use `t3.micro` instances with `LabInstanceProfile` and a `20 GiB` encrypted `gp3` root volume (`delete_on_termination = true`).
  - Enforce IMDSv2 (`http_tokens = "required"`) with `http_put_response_hop_limit = 1` so host bootstrap scripts can query `instance-id` and `availability-zone` while bridged containers cannot access `169.254.169.254`.
  - Run the container with `--read-only`, `--tmpfs /tmp:rw,noexec,nosuid,size=64m`, `--cap-drop ALL`, `--security-opt no-new-privileges:true`, and a read-only host OS release mount (`/opt/syspulse/host-os-release:/host/etc/os-release:ro`).
- **Resilient Auto Scaling & Dependency Ordering (`aws_autoscaling_group`):**
  - Place instances across `private_subnet_ids` (`min = 2`, `desired = 2`, `max = 4`) using `health_check_type = "ELB"` and `health_check_grace_period = 300`.
  - Enable `Rolling` `instance_refresh` (`min_healthy_percentage = 50`, `instance_warmup = 120`) targeting Launch Template `$Latest`.
  - Pass `private_nat_route_ids` from `modules/network` into `modules/compute` (`lifecycle.precondition`) and depend explicitly on `aws_lb_listener.http` to prevent EC2 boot race conditions before NAT egress is active.

## Alternatives Rejected
- **EC2 in public subnets with Elastic IPs / SSH port 22:** Increases attack surface, fails least-privilege security checks, and bypasses ALB health-checked traffic management.
- **EC2 health checks (`health_check_type = "EC2"`):** Fails to detect application or container-level crashes when the underlying VM remains healthy.
- **VPC Interface Endpoints (`ssm`, `ssmmessages`, `ec2messages`, `ecr`):** Adds hourly per-AZ charges (~$0.01/h per endpoint per AZ) that exceed a single NAT Gateway while still requiring internet egress for `ghcr.io`.
- **Self-signed TLS certificate on ALB or AWS WAF:** Self-signed certificates break standard automated HTTP verification without a managed domain/ACM, and WAF adds fixed monthly/rule costs unwarranted in a temporary Learner Lab.
- **ECS Fargate or EKS:** Adds control-plane cost (EKS) or omits host-level Linux/Docker/IMDSv2 infrastructure visibility targeted by this lab.

## Consequences & Trade-offs
- **Pros:** Multi-AZ fault tolerance, automated application-level self-healing, strong defense-in-depth (private subnets, SG chaining, IMDSv2 `hop_limit = 1`, encrypted `gp3`, read-only container), and deterministic NAT-before-EC2 provisioning.
- **Trade-offs:**
  - `enable_nat_gateway = true` is required in `terraform.tfvars` whenever deploying compute so private ASG nodes can run `dnf install` and `docker pull`; keeping `single_nat_gateway = true` saves ~50% on NAT cost at the expense of outbound egress HA during an AZ outage (existing healthy nodes still serve ALB traffic).
  - `var.app_image` defaults to `:latest` for lab convenience; production workloads should pin immutable version tags or SHA256 digests.
  - ALB access logging and HTTPS/ACM termination are deferred outside Learner Lab (production upgrade path: Route 53 + ACM TLS 1.3 listener on port `443` with HTTP `80` -> `443` redirect).
- **Documented `trivy` Suppressions (`modules/compute/main.tf`):**
  - `AVD-AWS-0053` (`aws_lb.this`): ALB is intentionally `internal = false` in public subnets to serve as the public entry point for the web workload while backend EC2 nodes remain isolated in private subnets.
  - `AVD-AWS-0054` (`aws_lb_listener.http`): Listener uses HTTP port `80` because AWS Academy Learner Lab provides no custom domain or DNS zone to validate an ACM TLS certificate; upgrading to HTTPS/ACM is a non-breaking listener addition outside Learner Lab.
  - `AVD-AWS-0104` (`aws_vpc_security_group_egress_rule.app_https_egress`): Outbound TCP `443` to `0.0.0.0/0` via NAT Gateway is required to pull images from `ghcr.io` (dynamic CDN IPs), reach AWS SSM, and update AL2023 packages, avoiding costly Interface Endpoints under FinOps constraints.
  - `AVD-AWS-0107` (`aws_vpc_security_group_ingress_rule.alb_http`): Internet-facing ALB intentionally allows inbound HTTP `80` from `var.alb_ingress_cidrs` (default `0.0.0.0/0`, restrictable per environment via variable validation).
