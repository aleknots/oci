output "bucket_name" {
  description = "Nome do bucket do state remoto"
  value       = oci_objectstorage_bucket.tf_state_bucket.name
}

output "bucket_namespace" {
  description = "Namespace do Object Storage (usado no backend.hcl da main-stack)"
  value       = oci_objectstorage_bucket.tf_state_bucket.namespace
}

output "backend_hcl_example" {
  description = "Trecho para o backend.hcl da main-stack (complete com as credenciais)"
  value       = <<-EOT
    bucket    = "${oci_objectstorage_bucket.tf_state_bucket.name}"
    namespace = "${oci_objectstorage_bucket.tf_state_bucket.namespace}"
    key       = "main-stack/terraform.tfstate"
    region    = "${var.region}"
    auth      = "APIKey"
  EOT
}
