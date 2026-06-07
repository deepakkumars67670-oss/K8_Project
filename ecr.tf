resource "aws_ecr_pull_through_cache_rule" "ecr_public" {
  ecr_repository_prefix = "ecr-public"
  upstream_registry_url = "public.ecr.aws"
}

# In production, I would add:
# - repository creation templates for scanning/encryption/tag immutability
# - lifecycle policies
# - CI that pushes the monolith image to private ECR
