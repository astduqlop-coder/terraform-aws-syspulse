locals {
  vpc_dns_resolver_cidr = "${cidrhost(var.vpc_cidr, 2)}/32"
}

data "aws_ssm_parameter" "al2023_ami" {
  name = var.ami_ssm_parameter_name
}

resource "aws_security_group" "alb" {
  name_prefix = "${var.name_prefix}-alb-sg-"
  description = "Security group for the internet-facing SysPulse Application Load Balancer."
  vpc_id      = var.vpc_id

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = "${var.name_prefix}-alb-sg"
  }
}

resource "aws_security_group" "app" {
  name_prefix = "${var.name_prefix}-app-sg-"
  description = "Security group for SysPulse EC2 instances in private subnets."
  vpc_id      = var.vpc_id

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = "${var.name_prefix}-app-sg"
  }
}

# trivy:ignore:AVD-AWS-0107 Internet-facing ALB intentionally accepts HTTP 80 from configured client CIDRs (var.alb_ingress_cidrs).
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  for_each = toset(var.alb_ingress_cidrs)

  security_group_id = aws_security_group.alb.id
  description       = "Allow inbound HTTP traffic to the internet-facing ALB."
  cidr_ipv4         = each.value
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Allow ALB to forward application traffic only to app instances."
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = var.app_port
  to_port                      = var.app_port
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "Allow application traffic exclusively from the ALB security group."
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = var.app_port
  to_port                      = var.app_port
  ip_protocol                  = "tcp"
}

# trivy:ignore:AVD-AWS-0104 Egress TCP 443 via NAT Gateway is required for GHCR image pulls, SSM endpoints, and AL2023 package repos; VPC Interface Endpoints are omitted under Learner Lab FinOps constraints.
resource "aws_vpc_security_group_egress_rule" "app_https_egress" {
  security_group_id = aws_security_group.app.id
  description       = "Allow outbound HTTPS for GHCR container image pulls, AWS SSM, and OS package repositories."
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "app_dns_udp_egress" {
  security_group_id = aws_security_group.app.id
  description       = "Allow UDP DNS queries exclusively to the VPC AmazonProvidedDNS resolver."
  cidr_ipv4         = local.vpc_dns_resolver_cidr
  from_port         = 53
  to_port           = 53
  ip_protocol       = "udp"
}

resource "aws_vpc_security_group_egress_rule" "app_dns_tcp_egress" {
  security_group_id = aws_security_group.app.id
  description       = "Allow TCP DNS queries exclusively to the VPC AmazonProvidedDNS resolver."
  cidr_ipv4         = local.vpc_dns_resolver_cidr
  from_port         = 53
  to_port           = 53
  ip_protocol       = "tcp"
}

# trivy:ignore:AVD-AWS-0053 ALB is intentionally internet-facing in public subnets to expose the SysPulse web endpoint.
resource "aws_lb" "this" {
  name                       = "${var.name_prefix}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true
  enable_deletion_protection = false

  tags = {
    Name = "${var.name_prefix}-alb"
  }
}

resource "aws_lb_target_group" "this" {
  name                 = "${var.name_prefix}-tg"
  port                 = var.app_port
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  deregistration_delay = 30

  health_check {
    enabled             = true
    path                = "/health"
    protocol            = "HTTP"
    port                = "traffic-port"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = {
    Name = "${var.name_prefix}-tg"
  }
}

# trivy:ignore:AVD-AWS-0054 AWS Academy Learner Lab provides no custom domain or ACM certificate for TLS termination; HTTPS/ACM upgrade path is documented in ADR-002.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}

resource "aws_launch_template" "this" {
  name_prefix            = "${var.name_prefix}-lt-"
  image_id               = nonsensitive(data.aws_ssm_parameter.al2023_ami.value)
  instance_type          = var.instance_type
  update_default_version = true
  vpc_security_group_ids = [aws_security_group.app.id]

  iam_instance_profile {
    name = var.instance_profile_name
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/templates/user_data.sh.tftpl", {
    app_port  = var.app_port
    app_image = var.app_image
  }))

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.name_prefix}-app"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name = "${var.name_prefix}-app-root"
    }
  }

  tags = {
    Name = "${var.name_prefix}-lt"
  }
}

resource "aws_autoscaling_group" "this" {
  name                      = "${var.name_prefix}-asg"
  vpc_zone_identifier       = var.private_subnet_ids
  min_size                  = var.asg_min_size
  desired_capacity          = var.asg_desired_capacity
  max_size                  = var.asg_max_size
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period
  target_group_arns         = [aws_lb_target_group.this.arn]

  launch_template {
    id      = aws_launch_template.this.id
    version = "$Latest"
  }

  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 50
      instance_warmup        = 120
    }
  }

  tag {
    key                 = "Name"
    value               = "${var.name_prefix}-app"
    propagate_at_launch = true
  }

  depends_on = [aws_lb_listener.http]

  lifecycle {
    precondition {
      condition     = var.asg_min_size <= var.asg_desired_capacity && var.asg_desired_capacity <= var.asg_max_size
      error_message = "ASG capacities must satisfy asg_min_size <= asg_desired_capacity <= asg_max_size."
    }

    precondition {
      condition     = alltrue([for id in var.private_nat_route_ids : length(id) > 0])
      error_message = "All private NAT Gateway route IDs must be provisioned before creating the ASG."
    }
  }
}
