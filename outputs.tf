output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value       = module.eks.cluster_endpoint
  description = "Private EKS endpoint. Reachable only from inside the VPC/network path."
}

output "vpc_id" {
  value = aws_vpc.this.id
}

output "private_subnet_ids" {
  value = [for subnet in aws_subnet.private : subnet.id]
}

output "service_name" {
  value = kubernetes_service.hello.metadata[0].name
}
