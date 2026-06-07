module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.36"

  cluster_name    = local.name
  cluster_version = var.kubernetes_version

  cluster_endpoint_public_access  = false
  cluster_endpoint_private_access = true

  enable_cluster_creator_admin_permissions = true

  vpc_id     = aws_vpc.this.id
  subnet_ids = [for subnet in aws_subnet.private : subnet.id]

  cluster_addons = {
    coredns = {
      most_recent = true
    }
    kube-proxy = {
      most_recent = true
    }
    vpc-cni = {
      most_recent = true
    }
    amazon-cloudwatch-observability = {
      most_recent = true
    }
  }

  eks_managed_node_groups = {
    app = {
      name           = "${local.name}-app"
      instance_types = var.node_instance_types

      min_size     = 2
      max_size     = 4
      desired_size = 2

      subnet_ids = [for subnet in aws_subnet.private : subnet.id]

      iam_role_additional_policies = {
        CloudWatchAgentServerPolicy = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
        AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
      }

      labels = {
        workload = "app"
      }
    }
  }

  tags = local.tags
}

# Ensure endpoints exist before node bootstrap tries to pull images or reach AWS APIs.
resource "time_sleep" "wait_for_endpoints" {
  depends_on = [
    aws_vpc_endpoint.interface,
    aws_vpc_endpoint.s3
  ]

  create_duration = "30s"
}
