# ------------------------------------------------------------------------------
# AVAILABILITY DOMAINS (ADs)
# ADs pertencem à tenancy: a consulta usa o OCID da tenancy.
# Cada região tem 1 ou 3 ADs, e nem todo shape existe em todos eles
# (ex.: em us-ashburn-1 o E2.1.Micro costuma estar só no AD-3).
# Por isso o AD de cada VM é escolhido automaticamente pelo shape disponível.
# ------------------------------------------------------------------------------
data "oci_identity_availability_domains" "ad" {
  compartment_id = var.tenancy_ocid
}

locals {
  ad_names = [for ad in data.oci_identity_availability_domains.ad.availability_domains : ad.name]
}

data "oci_core_shapes" "bastion" {
  for_each            = toset(local.ad_names)
  compartment_id      = var.compartment_ocid
  availability_domain = each.key

  filter {
    name   = "name"
    values = [var.bastion_shape]
  }
}

data "oci_core_shapes" "k8s" {
  for_each            = toset(local.ad_names)
  compartment_id      = var.compartment_ocid
  availability_domain = each.key

  filter {
    name   = "name"
    values = [var.instance_shape]
  }
}

locals {
  bastion_ads = [for ad in local.ad_names : ad if length(data.oci_core_shapes.bastion[ad].shapes) > 0]
  k8s_ads     = [for ad in local.ad_names : ad if length(data.oci_core_shapes.k8s[ad].shapes) > 0]

  bastion_ad = length(local.bastion_ads) > 0 ? local.bastion_ads[0] : local.ad_names[0]

  # AD dos nós ARM. A1 costuma faltar ("Out of host capacity") em um AD e sobrar em outro:
  #   k8s_availability_domain = 1..3 -> AD fixo (variable K8S_AD na pipeline)
  #   k8s_availability_domain = 0    -> automático: ADs que oferecem o shape, girando por k8s_ad_offset
  #                                     (a pipeline incrementa o offset a cada nova tentativa do apply)
  k8s_ad_pool = length(local.k8s_ads) > 0 ? local.k8s_ads : local.ad_names
  k8s_ad = (var.k8s_availability_domain > 0
    ? local.ad_names[min(var.k8s_availability_domain, length(local.ad_names)) - 1]
  : local.k8s_ad_pool[var.k8s_ad_offset % length(local.k8s_ad_pool)])

  # Bastion com shape Flex (ex.: A1.Flex onde não há E2.1.Micro) precisa de shape_config
  bastion_is_flex = endswith(var.bastion_shape, ".Flex")
  create_bastion  = !var.single_public_node
  bastion_is_a1   = local.create_bastion && var.bastion_shape == var.instance_shape

  # Soma dos recursos ARM (Ampere A1) pedidos, para conferir o limite Always Free (inclui o Bastion se ele for A1)
  a1_instance_count = 1 + var.worker_count + (local.bastion_is_a1 ? 1 : 0)
  a1_total_ocpus    = var.master_ocpus + var.worker_count * var.worker_ocpus + (local.bastion_is_a1 ? var.bastion_ocpus : 0)
  a1_total_memory   = var.master_memory_in_gbs + var.worker_count * var.worker_memory_in_gbs + (local.bastion_is_a1 ? var.bastion_memory_in_gbs : 0)
  total_boot_gbs    = (1 + var.worker_count + (local.create_bastion ? 1 : 0)) * tonumber(var.boot_volume_size_in_gbs)

  ssh_public_key = trimspace(file(var.ssh_public_key_path))

  # Token do kubeadm (formato exigido: 6 + 16 caracteres [a-z0-9]).
  # Derivado da chave da API (secreta) + OCID da VCN: estável entre execuções e sem provider extra.
  kubeadm_token_hash = sha256("${filesha256(pathexpand(var.private_key_path))}-${coalesce(local.vcn_id, "sem-rede")}-kubeadm")
  kubeadm_token      = "${substr(local.kubeadm_token_hash, 0, 6)}.${substr(local.kubeadm_token_hash, 6, 16)}"
}

# ------------------------------------------------------------------------------
# IMAGEM OFICIAL MAIS RECENTE DO ORACLE LINUX (compatível com cada shape)
# ------------------------------------------------------------------------------
data "oci_core_images" "srv_bst_image" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Oracle Linux"
  operating_system_version = var.os_version
  shape                    = var.bastion_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

data "oci_core_images" "srv_k8s_image" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Oracle Linux"
  operating_system_version = var.os_version
  shape                    = var.instance_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

# ------------------------------------------------------------------------------
# 1. BASTION HOST (srv-bst-<região>-01, sub-rede pública)
#    Padrão: AMD x86_64 VM.Standard.E2.1.Micro. Sem ele na região: VM.Standard.A1.Flex (bastion_shape)
#    ou nó único público (single_public_node = true), que dispensa o Bastion.
# ------------------------------------------------------------------------------
moved {
  from = oci_core_instance.srv_bst_01
  to   = oci_core_instance.srv_bst_01[0]
}

resource "oci_core_instance" "srv_bst_01" {
  count               = local.create_bastion ? 1 : 0
  availability_domain = local.bastion_ad
  compartment_id      = var.compartment_ocid
  display_name        = local.bastion_name
  shape               = var.bastion_shape

  freeform_tags = merge(local.compute_tags, { Role = "bastion" })
  defined_tags  = local.defined_tags

  dynamic "shape_config" {
    for_each = local.bastion_is_flex ? [1] : []
    content {
      ocpus         = var.bastion_ocpus
      memory_in_gbs = var.bastion_memory_in_gbs
    }
  }

  create_vnic_details {
    subnet_id        = local.public_subnet_id
    assign_public_ip = true
    display_name     = "vnic-${local.bastion_name}"
    hostname_label   = local.bastion_name
    private_ip       = local.bastion_ip
    freeform_tags    = merge(local.network_tags, { Role = "bastion" })
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.srv_bst_image.images[0].id
    boot_volume_size_in_gbs = var.boot_volume_size_in_gbs # mínimo aceito pela OCI: 47 GB
  }

  metadata = {
    ssh_authorized_keys = local.ssh_public_key
  }

  lifecycle {
    # A Oracle publica imagens novas todo mês: sem isto, cada plan recriaria as VMs.
    # Oracle-Tags: tags automáticas da OCI (veja tags.tf).
    ignore_changes = [source_details[0].source_id, metadata, defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]

    precondition {
      condition     = local.network_ready
      error_message = "A rede ainda não existe (outputs da network-stack vazios). Rode antes: Run workflow > stack = iac/network-stack > action = apply."
    }
    precondition {
      condition     = length(local.bastion_ads) > 0
      error_message = "O shape ${var.bastion_shape} do Bastion não existe em nenhum AD desta região (ex.: eu-madrid-3 não tem o E2.1.Micro). Crie a variable SINGLE_PUBLIC_NODE = true no environment da conta (uma VM só, que serve de Bastion)."
    }
    precondition {
      condition     = length(data.oci_core_images.srv_bst_image.images) > 0
      error_message = "Nenhuma imagem Oracle Linux ${var.os_version} encontrada para o shape ${var.bastion_shape} nesta região."
    }
  }
}

# ------------------------------------------------------------------------------
# 2. srv-k8s-<região>-01 (ARM64, padrão 2 OCPUs / 12 GB, sub-rede privada)
#    kind: roda o cluster inteiro em containers | kubeadm: control plane
# ------------------------------------------------------------------------------
resource "oci_core_instance" "srv_k8s_01" {
  availability_domain = local.k8s_ad
  compartment_id      = var.compartment_ocid
  display_name        = local.master_name
  shape               = var.instance_shape

  freeform_tags = merge(local.compute_tags, { Role = "k8s-control-plane" })
  defined_tags  = local.defined_tags

  shape_config {
    ocpus         = var.master_ocpus
    memory_in_gbs = var.master_memory_in_gbs
  }

  create_vnic_details {
    # Padrão: sub-rede privada, sem IP público (acesso pelo Bastion).
    # single_public_node: sub-rede pública com IP público (SSH só de bastion_allowed_cidr).
    subnet_id        = var.single_public_node ? local.public_subnet_id : local.private_subnet_id
    assign_public_ip = var.single_public_node
    display_name     = "vnic-${local.master_name}"
    hostname_label   = local.master_name
    private_ip       = local.master_ip
    freeform_tags    = merge(local.network_tags, { Role = "k8s-control-plane" })
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.srv_k8s_image.images[0].id
    boot_volume_size_in_gbs = var.boot_volume_size_in_gbs
  }

  metadata = merge(
    { ssh_authorized_keys = local.ssh_public_key },
    var.install_kubernetes ? {
      user_data = base64encode(var.cluster_mode == "kind"
        ? templatefile("${path.module}/templates/kind-node.sh.tftpl", {
          kind_version = var.kind_version
          cluster_name = "lab"
          worker_count = var.kind_worker_count
          node_image   = var.kind_node_image
          api_address  = local.master_ip
          host_mounts  = join(" ", var.kind_host_mounts)
        })
        : templatefile("${path.module}/templates/k8s-node.sh.tftpl", {
          role               = "master"
          kubernetes_version = var.kubernetes_version
          master_ip          = local.master_ip
          kubeadm_token      = local.kubeadm_token
          pod_network_cidr   = var.pod_network_cidr
      }))
    } : {}
  )

  lifecycle {
    # Imagem nova ou script novo não recriam o nó (o cloud-init só roda na criação).
    # availability_domain: mudar K8S_AD (ou o rodízio do retry) não recria um nó que já existe.
    ignore_changes = [availability_domain, source_details[0].source_id, metadata, defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]

    # Trava de custo: impede que o plan crie mais do que o Always Free cobre.
    precondition {
      condition     = !var.enforce_always_free || (local.a1_instance_count <= 2 && local.a1_total_ocpus <= 2 && local.a1_total_memory <= 12)
      error_message = "Acima do Always Free para Ampere A1 (máx. 2 instâncias, 2 OCPUs e 12 GB no total). Pedido: ${local.a1_instance_count} instâncias, ${local.a1_total_ocpus} OCPUs, ${local.a1_total_memory} GB. Reduza master/worker (com Bastion A1, use MASTER_OCPUS = 1 e MASTER_MEMORY = 6) ou defina enforce_always_free = false (o excedente será COBRADO)."
    }
    precondition {
      condition     = !var.single_public_node || var.worker_count == 0
      error_message = "single_public_node (nó único público) não usa workers em VMs: deixe worker_count = 0 (no modo kind os workers são containers dentro de ${local.master_name})."
    }
    precondition {
      condition     = var.cluster_mode == "kubeadm" || var.worker_count == 0
      error_message = "No modo kind os workers são containers dentro de ${local.master_name} (kind_worker_count); deixe worker_count = 0 ou use cluster_mode = \"kubeadm\"."
    }
    precondition {
      condition     = !var.enforce_always_free || local.total_boot_gbs <= 200
      error_message = "Os boot volumes somam ${local.total_boot_gbs} GB; o Always Free cobre 200 GB de block storage no total."
    }
    precondition {
      condition     = length(data.oci_core_images.srv_k8s_image.images) > 0
      error_message = "Nenhuma imagem Oracle Linux ${var.os_version} encontrada para o shape ${var.instance_shape} nesta região."
    }
  }
}

# ------------------------------------------------------------------------------
# 3. WORKERS EM VMs (só modo kubeadm; srv-k8s-<região>-02...: ARM64, sub-rede privada)
# ------------------------------------------------------------------------------
resource "oci_core_instance" "srv_k8s_worker" {
  count               = var.worker_count
  availability_domain = local.k8s_ad
  compartment_id      = var.compartment_ocid
  display_name        = format("srv-k8s-%s-%02d", local.region_code, count.index + 2)
  shape               = var.instance_shape

  freeform_tags = merge(local.compute_tags, { Role = "k8s-worker" })
  defined_tags  = local.defined_tags

  shape_config {
    ocpus         = var.worker_ocpus
    memory_in_gbs = var.worker_memory_in_gbs
  }

  create_vnic_details {
    subnet_id        = local.private_subnet_id
    assign_public_ip = false # 100% privado
    display_name     = format("vnic-srv-k8s-%s-%02d", local.region_code, count.index + 2)
    hostname_label   = format("srv-k8s-%s-%02d", local.region_code, count.index + 2)
    private_ip       = try(cidrhost(data.terraform_remote_state.network.outputs.private_subnet_cidr, 12 + count.index), null)
    freeform_tags    = merge(local.network_tags, { Role = "k8s-worker" })
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.srv_k8s_image.images[0].id
    boot_volume_size_in_gbs = var.boot_volume_size_in_gbs
  }

  metadata = merge(
    { ssh_authorized_keys = local.ssh_public_key },
    var.install_kubernetes ? {
      user_data = base64encode(templatefile("${path.module}/templates/k8s-node.sh.tftpl", {
        role               = "worker"
        kubernetes_version = var.kubernetes_version
        master_ip          = local.master_ip
        kubeadm_token      = local.kubeadm_token
        pod_network_cidr   = var.pod_network_cidr
      }))
    } : {}
  )

  lifecycle {
    ignore_changes = [availability_domain, source_details[0].source_id, metadata, defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}
