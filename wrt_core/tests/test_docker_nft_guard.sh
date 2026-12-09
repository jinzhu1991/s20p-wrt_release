#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
source <(sed 's/\r$//' "$ROOT/wrt_core/modules/docker.sh")

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
init="$test_dir/dockerd.init"
cat >"$init" <<'EOF'
#!/bin/sh
DOCKERD_CONF="${DOCKER_CONF_DIR}/daemon.json"
process_config() {
	local alt_config_file data_root log_level iptables ip6tables bip
	config_get data_root globals data_root "/opt/docker/"
	config_get log_level globals log_level "warn"
	config_get_bool iptables globals iptables "1"
	config_get_bool ip6tables globals ip6tables "0"
	json_add_string "log-level" "${log_level}"
	[ "${iptables}" -eq "1" ] && config_foreach iptables_add_blocking_rule firewall
}
EOF

_docker_stack_patch_nft_prereq_block "$init"
_docker_stack_patch_process_config_nftables "$init"
grep -Fq 'config_foreach iptables_add_blocking_rule firewall "${firewall_backend}"' "$init"
grep -Fq 'json_add_string "firewall-backend" "${firewall_backend}"' "$init"
echo 'PASS: Docker nftables blocked-interface rewrite is not skipped'
