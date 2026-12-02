#!/bin/bash
# experimento_mitm.sh
# Topologia: Condutor (vcan0) -> [mitm.py] -> Carro (vcan2)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${SCRIPT_DIR}"
CARLA_FOLDER_NAME="${CARLA_FOLDER_NAME:-carla-0-9-15}"
CONDA_ENV_NAME="${CONDA_ENV_NAME:-n4s_env}"
DBC_PATH="${DBC_PATH:-data/carla.dbc}"

MITM_TARGETS="0x601,0x604" #ID do ECU que sera negado
MITM_PAYLOAD="00,00,00,00;00"

echo "[Ambiente] Limpando vcans antigos..."
sudo -v
sudo modprobe vcan
for vcan in vcan0 vcan1 vcan2; do
    sudo ip link set down $vcan 2>/dev/null || true
    sudo ip link delete $vcan 2>/dev/null || true
done

echo "[Ambiente] Criando vcans..."
for vcan in vcan0 vcan1 vcan2; do
    sudo ip link add dev $vcan type vcan
    sudo ip link set up $vcan
done

echo "[Ambiente] Iniciando CARLA..."
./${CARLA_FOLDER_NAME}/CarlaUE4.sh -RenderOffScreen -quality-level=Low -nosound 2>/dev/null &
CARLA_PID=$!
sleep 10

echo "[Ambiente] Iniciando CARLA_client_module.py no vcan2 (Carro)..."
conda run -n "${CONDA_ENV_NAME}" python "${PROJECT_ROOT}/CARLA_client_module.py" --vcan "vcan2" &
CLIENT_PID=$!

echo "[Ambiente] Iniciando vehicle_controls_module.py no vcan0 (Condutor)..."
conda run -n "${CONDA_ENV_NAME}" python "${PROJECT_ROOT}/vehicle_controls_module.py" --dbc "${DBC_PATH}" --vcan "vcan0" &
CONTROLS_PID=$!

sleep 2

echo "[Ambiente] Iniciando mitm.py em modo PASSIVO..."
# O mitm.py vai ligar o vcan0 ao vcan2 e ficar a espera do ENTER
python "${PROJECT_ROOT}/mitm.py" --in-legit "vcan0" --out "vcan2" \
    --mitm-targets "${MITM_TARGETS}" --mitm-payload "${MITM_PAYLOAD}" &
MITM_PID=$!

echo "=============================================="
echo "[Ambiente] PRONTO! O carro está a funcionar NORMALMENTE."
echo "Vá para outro terminal e rode mitm.py"
echo "para iniciar o ataque MitM em tempo real."
echo "=============================================="

cleanup() {
    echo ""
    echo "[Ambiente] Encerrando..."
    kill ${MITM_PID} 2>/dev/null || true
    kill ${CONTROLS_PID} 2>/dev/null || true
    kill ${CLIENT_PID} 2>/dev/null || true
    kill ${CARLA_PID} 2>/dev/null || true
    
    for vcan in vcan0 vcan1 vcan2; do
        sudo ip link set down $vcan 2>/dev/null || true
        sudo ip link delete $vcan 2>/dev/null || true
    done
    echo "[Ambiente] Finalizado."
    exit 0
}

trap cleanup INT TERM
wait
