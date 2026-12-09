# Tags padrão (mesmo esquema da main-stack; veja iac/main-stack/tags.tf)
locals {
  common_tags = merge(
    {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      CostCenter  = var.cost_center
      ManagedBy   = "terraform"
      Stack       = "remote-backend-stack"
    },
    var.repository == "" ? {} : { Repository = var.repository },
    var.extra_tags,
  )

  defined_tags = length(var.defined_tags) > 0 ? var.defined_tags : null
}
