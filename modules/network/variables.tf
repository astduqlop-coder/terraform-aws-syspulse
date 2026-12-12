variable "name_prefix" {
  description = "Naming prefix applied to network resources."
  type        = string
}

variable "aws_region" {
  description = "AWS region used to construct service endpoint names."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "availability_zones" {
  description = "List of Availability Zones for multi-AZ subnet placement."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2
    error_message = "At least two Availability Zones must be provided."
  }
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets, aligned 1:1 with availability_zones."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.public_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "Every entry in public_subnet_cidrs must be a valid IPv4 CIDR block."
  }
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets, aligned 1:1 with availability_zones."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.private_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "Every entry in private_subnet_cidrs must be a valid IPv4 CIDR block."
  }
}

variable "map_public_ip_on_launch" {
  description = "Whether instances launched in public subnets receive a public IP by default."
  type        = bool
  default     = false
}

variable "enable_nat_gateway" {
  description = "Whether to provision NAT Gateway(s) for private subnet internet egress."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "Whether to deploy a single shared NAT Gateway instead of one per AZ when NAT is enabled."
  type        = bool
  default     = true
}
