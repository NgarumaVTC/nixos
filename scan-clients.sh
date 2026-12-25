#!/usr/bin/env bash
# Scan all booted NixOS diskless clients and create hardware inventory files.
# Usage: ./scan-clients.sh [IP...]
#   Without arguments: scans the DHCP range 172.20.90.141-172.20.90.160
#   With arguments:    scans only the given IPs
#
# Output: one file per client in ./inventory/futro-<SERIAL>.txt
#         (falls back to MAC address if serial is empty/generic)
#
# Prerequisites: SSH root access without password (client config allows it)

set -euo pipefail

OUTDIR="$(dirname "$0")/inventory"
mkdir -p "$OUTDIR"

# Determine targets
if [ $# -gt 0 ]; then
    TARGETS=("$@")
else
    TARGETS=()
    for i in $(seq 141 160); do
        TARGETS+=("172.20.90.$i")
    done
fi

# Find dmidecode in /nix/store on the remote host
DMI_CMD='DMI=$(ls /nix/store/*/bin/dmidecode 2>/dev/null | head -1); [ -z "$DMI" ] && DMI=dmidecode'
LSPCI_CMD='LSPCI=$(ls /nix/store/*/bin/lspci 2>/dev/null | head -1); [ -z "$LSPCI" ] && LSPCI=lspci'
LSUSB_CMD='LSUSB=$(ls /nix/store/*/bin/lsusb 2>/dev/null | head -1); [ -z "$LSUSB" ] && LSUSB=lsusb'
ETHTOOL_CMD='ETHTOOL=$(ls /nix/store/*/bin/ethtool 2>/dev/null | head -1); [ -z "$ETHTOOL" ] && ETHTOOL=ethtool'
SMARTCTL_CMD='SMARTCTL=$(ls /nix/store/*/bin/smartctl 2>/dev/null | head -1)'
SENSORS_CMD='SENSORS=$(ls /nix/store/*/bin/sensors 2>/dev/null | head -1)'

scan_host() {
    local ip="$1"
    local tmpfile
    tmpfile=$(mktemp)

    echo "--- Scanning $ip ---"

    # Quick SSH check (2s timeout)
    if ! ssh -o StrictHostKeyChecking=no -o ConnectTimeout=2 -o BatchMode=yes \
         root@"$ip" true 2>/dev/null; then
        echo "    SKIP: not reachable"
        rm -f "$tmpfile"
        return
    fi

    ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 root@"$ip" "
$DMI_CMD
$LSPCI_CMD
$LSUSB_CMD
$ETHTOOL_CMD
$SMARTCTL_CMD
$SENSORS_CMD

echo '=== SECTION: dmidecode -t 0 (BIOS) ==='
\$DMI -t 0 2>&1
echo ''
echo '=== SECTION: dmidecode -t 1 (System) ==='
\$DMI -t 1 2>&1
echo ''
echo '=== SECTION: dmidecode -t 2 (Baseboard) ==='
\$DMI -t 2 2>&1
echo ''
echo '=== SECTION: dmidecode -t 3 (Chassis) ==='
\$DMI -t 3 2>&1
echo ''
echo '=== SECTION: dmidecode -t 4 (CPU) ==='
\$DMI -t 4 2>&1
echo ''
echo '=== SECTION: dmidecode -t 17 (Memory) ==='
\$DMI -t 17 2>&1
echo ''
echo '=== SECTION: lscpu ==='
lscpu 2>&1
echo ''
echo '=== SECTION: lspci -vvv ==='
\$LSPCI -vvv 2>&1
echo ''
echo '=== SECTION: lsusb -v ==='
\$LSUSB -v 2>&1
echo ''
echo '=== SECTION: ip link show ==='
ip link show 2>&1
echo ''

# Determine primary NIC and run ethtool
NIC=\$(ip -o link show | grep -v lo | grep -v ip6tnl | awk -F': ' '{print \$2}' | head -1)
if [ -n \"\$NIC\" ]; then
    echo \"=== SECTION: ethtool \$NIC ===\"
    \$ETHTOOL \"\$NIC\" 2>&1
    echo ''
fi

echo '=== SECTION: lsblk ==='
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,SERIAL,ROTA,PHY-SEC,LOG-SEC 2>&1
echo ''
echo '=== SECTION: uname -a ==='
uname -a 2>&1
echo ''
echo '=== SECTION: /proc/cpuinfo ==='
cat /proc/cpuinfo 2>&1
echo ''
echo '=== SECTION: /proc/meminfo ==='
cat /proc/meminfo 2>&1
echo ''

# smartctl for each block device (if available)
if [ -n \"\$SMARTCTL\" ]; then
    for dev in /dev/sd?; do
        [ -b \"\$dev\" ] || continue
        echo \"=== SECTION: smartctl -a \$dev ===\"
        \$SMARTCTL -a \"\$dev\" 2>&1
        echo ''
    done
fi

# sensors (if available)
if [ -n \"\$SENSORS\" ]; then
    echo '=== SECTION: sensors ==='
    \$SENSORS 2>&1
    echo ''
fi
" > "$tmpfile" 2>&1

    # Extract serial and MAC for filename
    local serial mac filename
    serial=$(grep -A5 'System Information' "$tmpfile" | grep 'Serial Number:' | head -1 | awk -F': ' '{print $2}' | xargs)
    mac=$(grep -A1 'eno1\|enp' "$tmpfile" | grep 'link/ether' | head -1 | awk '{print $2}' | tr ':' '-')

    # Use serial unless empty/generic
    if [ -z "$serial" ] || [ "$serial" = "Not Specified" ] || [ "$serial" = "To Be Filled By O.E.M." ]; then
        if [ -n "$mac" ]; then
            filename="futro-${mac}.txt"
        else
            filename="futro-${ip}.txt"
        fi
    else
        filename="futro-${serial}.txt"
    fi

    # Generate summary header
    local product cpu_model cores ram_total bios_ver nic_mac storage
    product=$(grep 'Product Name:' "$tmpfile" | head -1 | awk -F': ' '{print $2}' | xargs)
    cpu_model=$(grep 'model name' "$tmpfile" | head -1 | awk -F': ' '{print $2}' | xargs)
    cores=$(grep 'Core Count:' "$tmpfile" | head -1 | awk -F': ' '{print $2}' | xargs)
    ram_total=$(grep 'MemTotal:' "$tmpfile" | awk '{printf "%.0f MiB", $2/1024}')
    bios_ver=$(grep 'Version:' "$tmpfile" | head -1 | awk -F': ' '{print $2}' | xargs)
    nic_mac=$(echo "$mac" | tr '-' ':')
    storage=$(grep -E '^\s*sd|^\s*nvme|^\s*mmcblk' "$tmpfile" | head -3)

    # Count memory slots
    local slots_total slots_used
    slots_total=$(grep -c 'Memory Device' "$tmpfile" 2>/dev/null || echo 0)
    # "Size: No Module Installed" = empty slot
    slots_used=$((slots_total - $(grep -c 'No Module Installed' "$tmpfile" 2>/dev/null || echo 0)))

    {
        echo "================================================================================"
        echo "  HARDWARE INVENTORY — ${product:-Unknown}"
        echo "  Collected: $(date +%Y-%m-%d) from $ip"
        echo "================================================================================"
        echo ""
        echo "SUMMARY"
        echo "-------"
        echo "  Device ID (Serial):   ${serial:-N/A}"
        echo "  Product:              ${product:-N/A}"
        echo "  BIOS:                 ${bios_ver:-N/A}"
        echo "  CPU:                  ${cpu_model:-N/A}, ${cores:-?} cores"
        echo "  RAM:                  ${ram_total} (${slots_used}/${slots_total} slots used)"
        echo "  Primary NIC MAC:      ${nic_mac:-N/A}"
        echo "  Storage:"
        if [ -n "$storage" ]; then
            echo "$storage" | sed 's/^/    /'
        else
            echo "    (none / diskless)"
        fi
        echo ""
        echo "================================================================================"
        echo ""
    } > "$OUTDIR/$filename"

    cat "$tmpfile" >> "$OUTDIR/$filename"
    echo "=== END OF INVENTORY ===" >> "$OUTDIR/$filename"

    rm -f "$tmpfile"
    echo "    OK: $OUTDIR/$filename"
}

echo "Scanning ${#TARGETS[@]} targets..."
echo ""

for ip in "${TARGETS[@]}"; do
    scan_host "$ip"
done

echo ""
echo "Done. Inventory files in $OUTDIR/"
