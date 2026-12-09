#!/usr/bin/env python3
"""Consulta, em cada AD da região, se há máquina ARM livre para o nó do Kubernetes.

Usa o relatório de capacidade da OCI (CreateComputeCapacityReport): uma consulta
de leitura, que não cria nada nem gera custo. Roda dentro da pipeline, antes do
terraform apply da main-stack; não é preciso rodar no seu computador.

Entrada (variáveis de ambiente, as mesmas da pipeline):
  TF_VAR_tenancy_ocid, TF_VAR_user_ocid, TF_VAR_fingerprint, TF_VAR_region, OCI_KEY_FILE
  CAPACITY_SHAPE   shape a consultar (padrão: TF_VAR_instance_shape ou VM.Standard.A1.Flex)
  CAPACITY_OCPUS   OCPUs da VM      (padrão: TF_VAR_master_ocpus ou 2)
  CAPACITY_MEMORY  memória em GB    (padrão: TF_VAR_master_memory_in_gbs ou 12)

Saída em $GITHUB_OUTPUT (quando existir):
  checked=true|false  false se a consulta não pôde ser feita (sem permissão, API fora)
  ad=N                número (1, 2 ou 3) do primeiro AD com capacidade; 0 se nenhum
  available_ads=1,3   todos os ADs com capacidade

Permissão necessária (docs/00-do-zero.md, passo 3.3):
  Allow group 'Default'/'TerraformGroup' to manage compute-capacity-reports in tenancy

Sempre termina com código 0: quem decide o que fazer é a pipeline.
"""
import os
import sys

import oci

AVAILABLE = "AVAILABLE"
LABELS = {
    "AVAILABLE": "disponível",
    "OUT_OF_HOST_CAPACITY": "sem capacidade",
    "HARDWARE_NOT_SUPPORTED": "shape não existe neste AD",
}


def env(name, default=None):
    value = os.environ.get(name, "").strip()
    return value or default


def write_outputs(**values):
    path = env("GITHUB_OUTPUT")
    if path:
        with open(path, "a") as out:
            for key, value in values.items():
                out.write(f"{key}={value}\n")


def summary(lines):
    path = env("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a") as out:
            out.write("\n".join(lines) + "\n")


def main():
    shape = env("CAPACITY_SHAPE", env("TF_VAR_instance_shape", "VM.Standard.A1.Flex"))
    ocpus = float(env("CAPACITY_OCPUS", env("TF_VAR_master_ocpus", "2")))
    memory = float(env("CAPACITY_MEMORY", env("TF_VAR_master_memory_in_gbs", "12")))
    tenancy = env("TF_VAR_tenancy_ocid")
    config = {
        "user": env("TF_VAR_user_ocid"),
        "fingerprint": env("TF_VAR_fingerprint"),
        "tenancy": tenancy,
        "region": env("TF_VAR_region"),
        "key_file": env("OCI_KEY_FILE"),
    }

    try:
        ads = [ad.name for ad in oci.identity.IdentityClient(config).list_availability_domains(tenancy).data]
        compute = oci.core.ComputeClient(config)
        results = []
        for index, ad in enumerate(ads, start=1):
            details = oci.core.models.CreateComputeCapacityReportDetails(
                compartment_id=tenancy,
                availability_domain=ad,
                shape_availabilities=[
                    oci.core.models.CreateCapacityReportShapeAvailabilityDetails(
                        instance_shape=shape,
                        instance_shape_config=oci.core.models.CapacityReportInstanceShapeConfig(
                            ocpus=ocpus, memory_in_gbs=memory
                        ),
                    )
                ],
            )
            report = compute.create_compute_capacity_report(details).data
            item = report.shape_availabilities[0]
            results.append((index, ad, item.availability_status, item.available_count))
    except (oci.exceptions.ServiceError, oci.exceptions.ClientError, oci.exceptions.RequestException) as error:
        detail = f"{error.status} {error.code}" if isinstance(error, oci.exceptions.ServiceError) else type(error).__name__
        hint = (" Falta na política do grupo: manage compute-capacity-reports in tenancy (docs/00-do-zero.md, passo 3.3)."
                if isinstance(error, oci.exceptions.ServiceError) and error.status in (401, 403, 404) else "")
        print(f"::warning::Não foi possível consultar a capacidade ARM ({detail}).{hint} "
              "O apply segue com o rodízio de ADs a cada tentativa.")
        write_outputs(checked="false", ad=0, available_ads="")
        return 0

    available = [index for index, _, status, _ in results if status == AVAILABLE]
    print(f"Capacidade de {shape} ({ocpus:g} OCPU, {memory:g} GB) na região {config['region']}:")
    table = ["| AD | Nome | Situação | VMs que cabem |", "| --- | --- | --- | --- |"]
    for index, ad, status, count in results:
        label = LABELS.get(status, status)
        print(f"  AD {index}  {ad:<28} {label}" + (f" (cabem {count})" if count else ""))
        table.append(f"| {index} | `{ad}` | {label} | {count if count is not None else '-'} |")

    summary([f"### Capacidade ARM: {shape} ({ocpus:g} OCPU, {memory:g} GB)", "", *table, ""])
    if available:
        print(f"Primeiro AD com capacidade: {available[0]}")
    else:
        print("::warning::Nenhum AD tem capacidade ARM agora.")
    write_outputs(checked="true", ad=available[0] if available else 0,
                  available_ads=",".join(map(str, available)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
