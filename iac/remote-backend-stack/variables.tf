variable "tenancy_ocid" {
  type        = string
  description = "OCID da Tenancy na OCI"
}

variable "user_ocid" {
  type        = string
  description = "OCID do Usuário na OCI (ex.: svc_terraform)"
}

variable "fingerprint" {
  type        = string
  description = "Fingerprint da Chave de API RSA"
}

variable "private_key_path" {
  type        = string
  description = "Caminho para a chave privada da API (.pem)"
  default     = "~/.oci/oci_api_key.pem"
}

variable "compartment_ocid" {
  type        = string
  description = "OCID do Compartimento onde o bucket será criado"
}

variable "region" {
  type        = string
  description = "Região da OCI"
  default     = "us-ashburn-1"
}

variable "bucket_name" {
  type        = string
  description = "Nome do bucket de Object Storage do state remoto"
  default     = "iac-tfstate-bucket"
}
