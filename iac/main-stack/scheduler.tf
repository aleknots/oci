# ------------------------------------------------------------------------------
# OCI RESOURCE SCHEDULER (Agendamentos Automáticos de Inicialização / Parada)
# ------------------------------------------------------------------------------

# 1. Agendamento para INICIAR instâncias de computação diariamente às 08:30 BRT
resource "oci_resource_scheduler_schedule" "start_instances_schedule" {
  count              = var.enable_resource_scheduler ? 1 : 0
  action             = "START_RESOURCE"
  compartment_id     = var.compartment_ocid
  display_name       = "sched-start-vms-0830-brt"
  description        = "Agendamento para iniciar todas as instâncias de computação diariamente"
  recurrence_type    = "CRON"
  recurrence_details = var.scheduler_start_cron
  local_time_zone    = var.scheduler_time_zone

  freeform_tags = merge(local.scheduler_tags, { Action = "start" })
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }

  dynamic "resources" {
    for_each = oci_core_instance.srv_bst_01
    content {
      id = resources.value.id
    }
  }

  resources {
    id = oci_core_instance.srv_k8s_01.id
  }

  dynamic "resources" {
    for_each = oci_core_instance.srv_k8s_worker
    content {
      id = resources.value.id
    }
  }
}

# 2. Agendamento para PARAR instâncias de computação diariamente às 18:30 BRT
resource "oci_resource_scheduler_schedule" "stop_instances_schedule" {
  count              = var.enable_resource_scheduler ? 1 : 0
  action             = "STOP_RESOURCE"
  compartment_id     = var.compartment_ocid
  display_name       = "sched-stop-vms-1830-brt"
  description        = "Agendamento para parar todas as instâncias de computação diariamente"
  recurrence_type    = "CRON"
  recurrence_details = var.scheduler_stop_cron
  local_time_zone    = var.scheduler_time_zone

  freeform_tags = merge(local.scheduler_tags, { Action = "stop" })
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }

  dynamic "resources" {
    for_each = oci_core_instance.srv_bst_01
    content {
      id = resources.value.id
    }
  }

  resources {
    id = oci_core_instance.srv_k8s_01.id
  }

  dynamic "resources" {
    for_each = oci_core_instance.srv_k8s_worker
    content {
      id = resources.value.id
    }
  }
}

# ------------------------------------------------------------------------------
# 3. POLÍTICA QUE AUTORIZA OS AGENDAMENTOS A LIGAR/DESLIGAR AS VMs
# Sem esta política os agendamentos existem, mas falham ao executar (o Resource
# Scheduler age como "resource principal" e precisa de permissão própria).
# ------------------------------------------------------------------------------
locals {
  scheduler_policy_statements = var.enable_resource_scheduler ? [
    for s in [oci_resource_scheduler_schedule.start_instances_schedule[0], oci_resource_scheduler_schedule.stop_instances_schedule[0]] :
    "Allow any-user to manage instance-family in compartment id ${var.compartment_ocid} where all{request.principal.type='resourceschedule',request.principal.id='${s.id}'}"
  ] : []
}

# Opcional (create_scheduler_policy = true): exige que o grupo do Terraform tenha "manage policies".
resource "oci_identity_policy" "scheduler_policy" {
  count          = var.enable_resource_scheduler && var.create_scheduler_policy ? 1 : 0
  compartment_id = var.compartment_ocid
  name           = "resource-scheduler-k8s-policy"
  description    = "Permite que os agendamentos do Resource Scheduler liguem e desliguem as VMs do lab k8s"
  statements     = local.scheduler_policy_statements

  freeform_tags = local.iam_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}
