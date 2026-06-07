# Hiive SRE Take-Home: Private EKS Service

This repository contains a Terraform implementation for a simple private EKS-hosted service, plus example observability monitors.

## What this deploys

- VPC with private subnets only
- No Internet Gateway and no public node IPs
- Private-only EKS control-plane endpoint
- EKS managed node group in private subnets
- VPC endpoints required for private EKS nodes to reach AWS APIs
- ECR pull-through cache rule so public images can be consumed through private ECR
- Demo Kubernetes Deployment and ClusterIP Service
- Amazon CloudWatch Observability EKS add-on for Container Insights and container logs
- Example Datadog monitor Terraform for production alerting

## Important deployment note

Because the Kubernetes API endpoint is private-only, the Terraform runner must have network access to the VPC. In a real environment, I would run this from:

1. a CI runner inside the VPC,
2. an AWS CodeBuild project attached to the VPC,
3. a private administration host reached through SSM Session Manager, or
4. a VPN/Direct Connect path into the VPC.

Running the Kubernetes provider from a normal laptop without VPC access will fail after the cluster is created because the private EKS API endpoint will not be reachable.

## Public image pulling without an Internet Gateway

The nodes do not pull directly from Docker Hub or other public registries. The intended pattern is:

1. Create an ECR pull-through cache rule.
2. Pull public images through the account's private ECR registry URI.
3. Nodes reach ECR through `ecr.api`, `ecr.dkr`, and S3 VPC endpoints.
4. The node subnets never need an Internet Gateway or NAT Gateway for image pulls.

For a production system, I would either:
- publish application images into private ECR from CI, or
- use ECR pull-through cache with repository creation templates and image scanning.

## Prerequisites

- Terraform >= 1.6
- AWS CLI configured with admin or equivalent deployment permissions
- kubectl
- A Terraform runner with network access to the private EKS endpoint
- Optional for Datadog monitors:
  - `DATADOG_API_KEY`
  - `DATADOG_APP_KEY`
  - `DATADOG_SITE` such as `datadoghq.com`

## Deploy

```bash
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

After apply, from a machine with VPC access:

```bash
aws eks update-kubeconfig --region us-east-1 --name hiive-sre-demo
kubectl -n hiive-demo get pods
kubectl -n hiive-demo get svc
kubectl -n hiive-demo port-forward svc/hello 8080:80
curl http://localhost:8080
```

## Destroy

```bash
terraform destroy
```

## Design decisions

The cluster endpoint is private-only because the stated requirement says the cluster should not be publicly exposed. This reduces attack surface, but it also means administration must happen from a trusted private network path such as VPN, private CI, or SSM.

I intentionally avoided a NAT Gateway and Internet Gateway. That is stricter than many private EKS examples. The tradeoff is that every AWS dependency required at runtime must be represented as a VPC endpoint, and public container dependencies must be mirrored or pulled through private ECR. This makes egress more controlled and auditable, at the cost of slightly more setup complexity.

## Security decisions

- No public subnets and no Internet Gateway.
- No public EKS endpoint.
- Node security group egress can be narrowed further after endpoint discovery; this sample keeps HTTPS egress practical for EKS bootstrap.
- ECR image access occurs through private endpoints.
- SSM permissions are attached to nodes for private operational access without SSH bastions.
- Kubernetes Service is `ClusterIP`, so the app is not exposed externally by default.
- CloudWatch Observability is enabled early so cluster issues are visible from initial deployment.

## How I would expose this app to the internet without a public EKS endpoint

I would keep the EKS API private and expose only the application data plane. The preferred pattern is:

1. Add private or public AWS Load Balancer Controller, depending on whether the app is public.
2. Use an internet-facing ALB in dedicated public subnets, while keeping worker nodes in private subnets.
3. Use Kubernetes Ingress to route to private ClusterIP services.
4. Put AWS WAF, ACM TLS, access logs, security headers, and rate limits in front.
5. Restrict node security groups so only the ALB can reach service NodePorts/pods.
6. Keep the Kubernetes API endpoint private; public users never touch it.

If public subnets are completely disallowed, I would use CloudFront + VPC origin/private ALB patterns where available, or a controlled ingress account/VPC connected through PrivateLink, but for a typical web app the internet-facing ALB with private worker nodes is the cleanest AWS-native boundary.
