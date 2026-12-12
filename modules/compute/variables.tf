variable "name_prefix" {
  description = "Naming prefix applied to compute resources."
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC where compute and load balancer resources are deployed."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC, used to derive the AmazonProvidedDNS resolver IP."
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs for the internet-facing Application Load Balancer."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "At least two public subnet IDs are required for the ALB."
  }
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for the Auto Scaling Group."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "At least two private subnet IDs are required for Multi-AZ ASG placement."
  }
}

variable "alb_ingress_cidrs" {
  description = "List of IPv4 CIDR blocks permitted to access the ALB on HTTP port 80."
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = length(var.alb_ingress_cidrs) > 0 && alltrue([for c in var.alb_ingress_cidrs : can(cidrhost(c, 0))])
    error_message = "alb_ingress_cidrs must be a non-empty list of valid IPv4 CIDR blocks."
  }
}

variable "app_port" {
  description = "TCP port exposed by the SysPulse container and target group."
  type        = number
  default     = 8000

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be between 1 and 65535."
  }
}

variable "app_image" {
  description = "OCI container image reference for SysPulse."
  type        = string
  default     = "ghcr.io/astduqlop-coder/syspulse:latest"

  validation {
    condition     = length(trimspace(var.app_image)) > 0
    error_message = "app_image must not be empty."
  }
}

variable "instance_type" {
  description = "EC2 instance type for Auto Scaling Group nodes."
  type        = string
  default     = "t3.micro"
}

variable "instance_profile_name" {
  description = "Name of the pre-existing IAM instance profile attached to EC2 instances."
  type        = string
  default     = "LabInstanceProfile"

  validation {
    condition     = length(trimspace(var.instance_profile_name)) > 0
    error_message = "instance_profile_name must not be empty."
  }
}

variable "ami_ssm_parameter_name" {
  description = "SSM Parameter Store path for the Amazon Linux 2023 AMI ID."
  type        = string
  default     = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

variable "root_volume_size" {
  description = "Size in GiB of the encrypted gp3 root EBS volume."
  type        = number
  default     = 20

  validation {
    condition     = var.root_volume_size >= 8
    error_message = "root_volume_size must be at least 8 GiB."
  }
}

variable "asg_min_size" {
  description = "Minimum number of EC2 instances in the Auto Scaling Group."
  type        = number
  default     = 2

  validation {
    condition     = var.asg_min_size >= 1
    error_message = "asg_min_size must be at least 1."
  }
}

variable "asg_desired_capacity" {
  description = "Desired number of EC2 instances in the Auto Scaling Group."
  type        = number
  default     = 2

  validation {
    condition     = var.asg_desired_capacity >= 1
    error_message = "asg_desired_capacity must be at least 1."
  }
}

variable "asg_max_size" {
  description = "Maximum number of EC2 instances in the Auto Scaling Group."
  type        = number
  default     = 4

  validation {
    condition     = var.asg_max_size >= 1
    error_message = "asg_max_size must be at least 1."
  }
}

variable "health_check_grace_period" {
  description = "Seconds after instance launch before ELB health checks begin."
  type        = number
  default     = 300

  validation {
    condition     = var.health_check_grace_period >= 60
    error_message = "health_check_grace_period must be at least 60 seconds."
  }
}

variable "private_nat_route_ids" {
  description = "Private NAT Gateway route IDs referenced to prevent EC2 boot race conditions when NAT is enabled."
  type        = list(string)
  default     = []
}
