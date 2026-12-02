#!/usr/bin/env bash
set -e
if ! command -v vivado &> /dev/null; then
    source /tools/Xilinx/2026.1/Vivado/settings64.sh
fi
JAVA_OPTS="-Xmx2g" ./mill -i --no-build-lock root.buildCore --target gamebub_rev4
