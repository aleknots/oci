#!/usr/bin/env bash
# ==============================================================================
# Limpeza da infraestrutura DESTE projeto na OCI.
#
# Uso:
#   bash iac/scripts/destroy-all.sh                         # destrói main-stack e network-stack e limpa órfãos do projeto
#   bash iac/scripts/destroy-all.sh --include-state-bucket  # também apaga o bucket do state (tudo, inclusive histórico)
#   bash iac/scripts/destroy-all.sh --yes                   # não pede confirmação
#
# Segurança: só toca em recursos com os nomes criados por este projeto
#   (VMs srv-bst-<região>-01 / srv-k8s-<região>-NN, VCN lab-vcn-<região>, agendamentos sched-*-vms-*, política
#   resource-scheduler-k8s-policy e, se pedido, o bucket do state). Nada mais do compartimento é afetado.
#
# Pré-requisitos: terraform >= 1.12, python3, iac/main-stack/terraform.tfvars e iac/main-stack/backend.hcl.
# ==============================================================================
set -euo pipefail

INCLUDE_BUCKET=false
ASSUME_YES=false
for arg in "$@"; do
  case "$arg" in
    --include-state-bucket) INCLUDE_BUCKET=true ;;
    --yes) ASSUME_YES=true ;;
    -h | --help)
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *)
      echo "Opção desconhecida: $arg" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MAIN_DIR="${REPO_ROOT}/iac/main-stack"
TFVARS="${MAIN_DIR}/terraform.tfvars"

if [ ! -f "$TFVARS" ]; then
  echo "❌ ${TFVARS} não encontrado (copie de terraform.tfvars.example e preencha)." >&2
  exit 1
fi

echo "⚠️  Isto vai destruir as VMs, a rede lab-vcn-<região> e os agendamentos deste projeto na OCI."
[ "$INCLUDE_BUCKET" = true ] && echo "⚠️  E também o BUCKET DO STATE, com todo o histórico."
if [ "$ASSUME_YES" != true ]; then
  read -r -p "Digite DESTRUIR para continuar: " answer
  [ "$answer" = "DESTRUIR" ] || {
    echo "Cancelado."
    exit 1
  }
fi

# 1. Caminho normal: terraform destroy da main-stack e depois da network-stack (state remoto)
for STACK_DIR in "$MAIN_DIR" "${REPO_ROOT}/iac/network-stack"; do
  echo "🧹 [1/2] terraform destroy em ${STACK_DIR#"$REPO_ROOT"/}..."
  if [ -f "${STACK_DIR}/backend.hcl" ]; then
    (cd "$STACK_DIR" && terraform init -input=false -backend-config=backend.hcl >/dev/null && terraform destroy -auto-approve -var-file="$TFVARS") ||
      echo "⚠️  terraform destroy falhou; seguindo para a limpeza de órfãos."
  else
    echo "ℹ️  ${STACK_DIR}/backend.hcl não encontrado; pulando o terraform destroy."
  fi
done

# 2. Rede de segurança: remove órfãos com os nomes do projeto via OCI Python SDK
command -v python3 >/dev/null || {
  echo "⚠️  python3 não encontrado; limpeza de órfãos ignorada."
  exit 0
}
python3 -c "import oci" 2>/dev/null || {
  echo "📦 Instalando o OCI Python SDK..."
  pip install --user --quiet oci 2>/dev/null || pip install --break-system-packages --quiet oci
}

echo "🧹 [2/2] Procurando órfãos do projeto..."
TFVARS="$TFVARS" INCLUDE_BUCKET="$INCLUDE_BUCKET" python3 - <<'PY'
import os, re, time
import oci

def parse_tfvars(path):
    out = {}
    with open(path) as f:
        for line in f:
            m = re.match(r'^\s*([A-Za-z0-9_]+)\s*=\s*"([^"]*)"', line)
            if m:
                out[m.group(1)] = m.group(2)
    return out

tf = parse_tfvars(os.environ["TFVARS"])
cfg = {
    "user": tf["user_ocid"],
    "key_file": os.path.expanduser(tf["private_key_path"]),
    "fingerprint": tf["fingerprint"],
    "tenancy": tf["tenancy_ocid"],
    "region": tf.get("region", "us-ashburn-1"),
}
comp = tf.get("compartment_ocid", tf["tenancy_ocid"])
bucket_name = tf.get("bucket_name", "iac-tfstate-bucket")

compute = oci.core.ComputeClient(cfg)
net = oci.core.VirtualNetworkClient(cfg)
osc = oci.object_storage.ObjectStorageClient(cfg)
sched = oci.resource_scheduler.ScheduleClient(cfg)
identity = oci.identity.IdentityClient(cfg)

def quiet(fn, *a, **kw):
    try:
        return fn(*a, **kw)
    except oci.exceptions.ServiceError as e:
        if e.status != 404:
            print(f"      aviso: {e.code} {e.message}")

# Agendamentos do Resource Scheduler
for s in oci.pagination.list_call_get_all_results(sched.list_schedules, compartment_id=comp).data:
    if re.fullmatch(r"sched-(start|stop)-vms-.*", s.display_name or "") and s.lifecycle_state != "DELETED":
        print(f"   -> Agendamento {s.display_name}")
        quiet(sched.delete_schedule, s.id)

# Política opcional do scheduler
for p in identity.list_policies(compartment_id=comp).data:
    if p.name == "resource-scheduler-k8s-policy":
        print(f"   -> Política {p.name}")
        quiet(identity.delete_policy, p.id)

# VMs do projeto
NAME = re.compile(r"srv-(bst|k8s)(-[a-z]{3})?-\d\d")
targets = [i for i in oci.pagination.list_call_get_all_results(compute.list_instances, compartment_id=comp).data
           if NAME.fullmatch(i.display_name or "") and i.lifecycle_state not in ("TERMINATED", "TERMINATING")]
for i in targets:
    print(f"   -> VM {i.display_name}")
    quiet(compute.terminate_instance, i.id, preserve_boot_volume=False)
while targets:
    time.sleep(10)
    targets = [i for i in targets if compute.get_instance(i.id).data.lifecycle_state != "TERMINATED"]

# VCN do projeto e seus filhos
for vcn in [v for v in net.list_vcns(compartment_id=comp).data if re.fullmatch(r"lab-vcn(-[a-z]{3})?", v.display_name or "")]:
    if vcn.lifecycle_state != "AVAILABLE":
        continue
    print(f"   -> VCN {vcn.display_name}")
    for s in net.list_subnets(compartment_id=comp, vcn_id=vcn.id).data:
        quiet(net.delete_subnet, s.id)
    time.sleep(5)
    rts = [r for r in net.list_route_tables(compartment_id=comp, vcn_id=vcn.id).data if r.id != vcn.default_route_table_id]
    for r in rts:
        quiet(net.update_route_table, r.id, oci.core.models.UpdateRouteTableDetails(route_rules=[]))
    for g in net.list_nat_gateways(compartment_id=comp, vcn_id=vcn.id).data:
        quiet(net.delete_nat_gateway, g.id)
    for g in net.list_internet_gateways(compartment_id=comp, vcn_id=vcn.id).data:
        quiet(net.delete_internet_gateway, g.id)
    time.sleep(5)
    for r in rts:
        quiet(net.delete_route_table, r.id)
    for sl in net.list_security_lists(compartment_id=comp, vcn_id=vcn.id).data:
        if sl.id != vcn.default_security_list_id:
            quiet(net.delete_security_list, sl.id)
    time.sleep(5)
    quiet(net.delete_vcn, vcn.id)

# Bucket do state (somente com --include-state-bucket); versionado: apaga todas as versões
if os.environ["INCLUDE_BUCKET"] == "true":
    ns = osc.get_namespace().data
    print(f"   -> Bucket {bucket_name} (todas as versões)")
    versions = oci.pagination.list_call_get_all_results(osc.list_object_versions, ns, bucket_name).data
    for v in getattr(versions, "items", versions) or []:
        quiet(osc.delete_object, ns, bucket_name, v.name, version_id=v.version_id)
    quiet(osc.delete_bucket, ns, bucket_name)

print("✅ Limpeza concluída.")
PY
