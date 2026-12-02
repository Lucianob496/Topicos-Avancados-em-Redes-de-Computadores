#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${SCRIPT_DIR}"
CARLA_FOLDER_NAME="${CARLA_FOLDER_NAME:-carla-0-9-15}"
CONDA_ENV_NAME="${CONDA_ENV_NAME:-n4s_env}"
DBC_PATH="${DBC_PATH:-data/carla.dbc}"

echo "[Ambiente] Limpando vcans antigos..."
sudo -v
sudo modprobe vcan
for vcan in vcan0 vcan1 vcan2; do
    sudo ip link set down $vcan 2>/dev/null || true
    sudo ip link delete $vcan 2>/dev/null || true
done

echo "[Ambiente] Criando vcans isolados..."
for vcan in vcan0 vcan1 vcan2; do
    sudo ip link add dev $vcan type vcan
    sudo ip link set up $vcan
done

echo "[Ambiente] Iniciando CARLA..."
./${CARLA_FOLDER_NAME}/CarlaUE4.sh -RenderOffScreen -quality-level=Low -nosound 2>/dev/null &
CARLA_PID=$!

sleep 10

echo "[Ambiente] Iniciando CARLA_client_module.py no vcan2..."
conda run -n "${CONDA_ENV_NAME}" python "${PROJECT_ROOT}/CARLA_client_module.py" --vcan "vcan2" &
CLIENT_PID=$!

echo "[Ambiente] Iniciando vehicle_controls_module.py no vcan0 (condutor)..."
conda run -n "${CONDA_ENV_NAME}" python "${PROJECT_ROOT}/vehicle_controls_module.py" --dbc "${DBC_PATH}" --vcan "vcan0" &
CONTROLS_PID=$!

echo "=============================================="
echo "[Ambiente] Simulador e vcans prontos!"
echo ""
echo "Para iniciar o ataque MitM, abra OUTRO terminal e rode:"
echo "  python3 mitm.py"
echo "=============================================="

cleanup() {
    echo ""
    echo "[Ambiente] Encerrando processos..."
    # Tenta matar o mitm.py caso ele ainda esteja a correr no outro terminal
    pkill -f "mitm.py" 2>/dev/null || true
    
    kill ${CONTROLS_PID} 2>/dev/null || true
    kill ${CLIENT_PID} 2>/dev/null || true
    kill ${CARLA_PID} 2>/dev/null || true
    
    if [[ -f "${PROJECT_ROOT}/2_down_environment.sh" ]]; then
        VCAN_INTERFACE=vcan0 VCAN_ATTACKER=vcan1 bash "${PROJECT_ROOT}/2_down_environment.sh"
    else
        for vcan in vcan0 vcan1 vcan2; do
            sudo ip link set down $vcan 2>/dev/null || true
            sudo ip link delete $vcan 2>/dev/null || true
        done
    fi
    echo "[Ambiente] Finalizado."
    exit 0
}

trap cleanup INT TERM
wait
