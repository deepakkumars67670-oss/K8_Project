locals {
  name = var.name

  azs = slice(data.aws_availability_zones.available.names, 0, length(var.private_subnet_cidrs))

  app_image = coalesce(
    var.app_image,
    "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/ecr-public/nginx/nginx:stable"
  )

  tags = {
    Project     = "hiive-sre-takehome"
    ManagedBy   = "terraform"
    Environment = "demo"
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}
