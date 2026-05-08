#!/usr/bin/env bash
# verify_cluster.sh — Run from Jenkins after Ansible playbooks complete.
# Reads inventory (first arg) and spot-checks cluster from a seed node.
set -euo pipefail

INVENTORY="${1:-ansible/inventory/hosts.yml}"
SEED_NODE=$(grep 'ansible_host' "$INVENTORY" | grep 'seed1' | head -1 | awk '{print $2}' | cut -d= -f2)

if [[ -z "$SEED_NODE" ]]; then
    echo "ERROR: Could not determine seed node from $INVENTORY"
    exit 1
fi

echo "=== Cassandra Cluster Verification ==="
echo "Seed node: $SEED_NODE"
echo ""

SSH_CMD="ssh -o StrictHostKeyChecking=no -o BatchMode=yes cassandra-ops@${SEED_NODE}"

echo "--- nodetool status ---"
$SSH_CMD sudo nodetool status

echo ""
echo "--- checking for Down nodes ---"
if $SSH_CMD sudo nodetool status | grep -q '^DN '; then
    echo "FAIL: One or more nodes are DOWN"
    exit 1
fi
echo "PASS: All nodes Up/Normal"

echo ""
echo "--- checking for joining nodes ---"
if $SSH_CMD sudo nodetool status | grep -q '^UJ '; then
    echo "WARN: One or more nodes still joining (UJ)"
fi

echo ""
echo "--- nodetool describecluster ---"
$SSH_CMD sudo nodetool describecluster

echo ""
echo "=== Verification complete ==="
