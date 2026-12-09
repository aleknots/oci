# ------------------------------------------------------------------------------
# TAGS PADRÃO
# Todo recurso recebe as tags comuns (freeform) + Component (e Role nas VMs).
# Servem para filtrar no console, achar o dono, ratear custo (Cost Analysis
# agrupa por tag) e saber que o recurso é gerenciado pelo Terraform.
#
# Freeform tags: chave/valor livres, não exigem nada criado antes.
# Defined tags: opcionais (var.defined_tags), exigem um Tag Namespace criado
# antes na tenancy. Veja docs/00-do-zero.md, passo "Tags".
# ------------------------------------------------------------------------------
locals {
  common_tags = merge(
    {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      CostCenter  = var.cost_center
      ManagedBy   = "terraform"
      Stack       = "main-stack"
    },
    var.repository == "" ? {} : { Repository = var.repository },
    var.extra_tags,
  )

  network_tags   = merge(local.common_tags, { Component = "network" })
  compute_tags   = merge(local.common_tags, { Component = "compute" })
  scheduler_tags = merge(local.common_tags, { Component = "scheduler" })
  iam_tags       = merge(local.common_tags, { Component = "iam" })

  # null = o Terraform não gerencia defined tags (nenhum diff). Só envia quando
  # var.defined_tags tiver algo.
  defined_tags = length(var.defined_tags) > 0 ? var.defined_tags : null
}

# Contas novas têm a Tag Default "Oracle-Tags" (CreatedBy / CreatedOn), aplicada
# pela própria OCI em todo recurso criado. Cada recurso ignora essas duas chaves
# (lifecycle.ignore_changes) para o plan não tentar removê-las a cada execução.
