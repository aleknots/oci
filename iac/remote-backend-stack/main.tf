# Obtém o namespace de Object Storage da Tenancy OCI (é único por tenancy)
data "oci_objectstorage_namespace" "ns" {
  compartment_id = var.tenancy_ocid
}

# Bucket de Object Storage para o state remoto da main-stack (Always Free: 20 GB)
resource "oci_objectstorage_bucket" "tf_state_bucket" {
  compartment_id = var.compartment_ocid
  name           = var.bucket_name
  namespace      = data.oci_objectstorage_namespace.ns.namespace
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"
  versioning     = "Enabled" # guarda versões antigas do state: dá para voltar se algo corromper

  freeform_tags = merge(local.common_tags, { Component = "terraform-state" })
  defined_tags  = local.defined_tags

  lifecycle {
    # Oracle-Tags: tags automáticas da OCI (CreatedBy / CreatedOn)
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]

    # O bucket guarda o state de toda a infraestrutura: não deixe um destroy acidental apagá-lo.
    # Para destruir de propósito, mude para false (veja o README desta stack).
    prevent_destroy = true
  }
}
