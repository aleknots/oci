# Budget de custo da conta OCI: alerta por e-mail se o gasto passar de 20 no mês.
# O valor está na moeda de faturamento da conta (BRL numa conta do Brasil): o budget da OCI não tem campo de moeda.
# O budget só envia alertas: não bloqueia nem desliga recursos.
# Recursos Always Free custam 0 e não contam para o budget.

# Budgets ficam sempre no compartment root (tenancy).
resource "oci_budget_budget" "lab_budget" {
  compartment_id = var.tenancy_ocid
  display_name   = "budget-lab-${var.budget_amount}"
  description    = "Budget mensal do lab de estudos OCI"
  amount         = var.budget_amount
  reset_period   = "MONTHLY"

  # Monitora a conta inteira (compartment root e todos os filhos)
  target_type = "COMPARTMENT"
  targets     = [var.tenancy_ocid]

  freeform_tags = merge(local.common_tags, { Component = "budget" })
  defined_tags  = local.defined_tags

  lifecycle {
    # Oracle-Tags: tags automáticas da OCI (CreatedBy / CreatedOn)
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# Alerta 1: gasto real chegou a 50% (10 com o padrão de 20)
resource "oci_budget_alert_rule" "actual_50" {
  budget_id      = oci_budget_budget.lab_budget.id
  display_name   = "real-50pct"
  type           = "ACTUAL"
  threshold      = 50
  threshold_type = "PERCENTAGE"
  recipients     = var.alert_email
  message        = "OCI lab: gasto real atingiu 50% do budget de ${var.budget_amount} (moeda da conta)."
}

# Alerta 2: gasto real chegou a 100% (20 com o padrão)
resource "oci_budget_alert_rule" "actual_100" {
  budget_id      = oci_budget_budget.lab_budget.id
  display_name   = "real-100pct"
  type           = "ACTUAL"
  threshold      = 100
  threshold_type = "PERCENTAGE"
  recipients     = var.alert_email
  message        = "OCI lab: gasto real atingiu 100% do budget de ${var.budget_amount} (moeda da conta). Verifique recursos pagos ligados."
}

# Alerta 3: a previsão de gasto do mês passa de 100% (avisa antes de acontecer)
resource "oci_budget_alert_rule" "forecast_100" {
  budget_id      = oci_budget_budget.lab_budget.id
  display_name   = "previsto-100pct"
  type           = "FORECAST"
  threshold      = 100
  threshold_type = "PERCENTAGE"
  recipients     = var.alert_email
  message        = "OCI lab: a previsão de gasto do mês passa do budget de ${var.budget_amount} (moeda da conta)."
}
