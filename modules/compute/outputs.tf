output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer."
  value       = aws_lb.this.dns_name
}

output "alb_url" {
  description = "HTTP URL of the Application Load Balancer."
  value       = "http://${aws_lb.this.dns_name}"
}

output "alb_arn" {
  description = "ARN of the Application Load Balancer."
  value       = aws_lb.this.arn
}

output "asg_name" {
  description = "Name of the Auto Scaling Group."
  value       = aws_autoscaling_group.this.name
}

output "launch_template_id" {
  description = "ID of the EC2 Launch Template."
  value       = aws_launch_template.this.id
}

output "target_group_arn" {
  description = "ARN of the ALB Target Group."
  value       = aws_lb_target_group.this.arn
}

output "sg_alb_id" {
  description = "ID of the ALB security group."
  value       = aws_security_group.alb.id
}

output "sg_app_id" {
  description = "ID of the application EC2 security group."
  value       = aws_security_group.app.id
}
