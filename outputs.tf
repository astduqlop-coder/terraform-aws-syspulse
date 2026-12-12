output "vpc_id" {
  description = "ID of the SysPulse VPC."
  value       = module.network.vpc_id
}

output "vpc_cidr_block" {
  description = "CIDR block of the SysPulse VPC."
  value       = module.network.vpc_cidr_block
}

output "public_subnet_ids" {
  description = "List of public subnet IDs."
  value       = module.network.public_subnet_ids
}

output "private_subnet_ids" {
  description = "List of private subnet IDs."
  value       = module.network.private_subnet_ids
}

output "public_route_table_id" {
  description = "ID of the public route table."
  value       = module.network.public_route_table_id
}

output "private_route_table_ids" {
  description = "List of private route table IDs (one per AZ)."
  value       = module.network.private_route_table_ids
}

output "nat_gateway_ids" {
  description = "List of provisioned NAT Gateway IDs (empty when disabled)."
  value       = module.network.nat_gateway_ids
}

output "s3_vpc_endpoint_id" {
  description = "ID of the S3 Gateway VPC Endpoint."
  value       = module.network.s3_vpc_endpoint_id
}
