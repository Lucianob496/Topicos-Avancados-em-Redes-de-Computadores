#!/bin/bash
# gate.sh — Sobe o YES, CARLA CAN com o gateway em série.
#
# Topologia:
#   atacante (vcan1) --> [gateway.py filtra] --> vcan0 --> simulador
#
# Este script NÃO usa o 1_up_environment.sh do yes-carla-can porque aquele script
# cria uma ponte bidirecional via can-gw entre vcan0 e vcan1, o que faria o
# ataque chegar ao carro sem passar pelo gateway.
#
# Modos de bloqueio (--mode):
#   dos        : bloqueia 0x000 (DoS)                         [default]
#   handbrake  : bloqueia 0x000 + 0x604 (DoS + spoofing handbrake)
#   rate-only  : sem blacklist, só rate limit 50 msg/s
#   custom     : usa --blocked para definir a lista
#
# Exemplos:
#   ./gate.sh                        # só DoS
#   ./gate.sh --mode handbrake       # DoS + handbrake
#   ./gate.sh --mode rate-only       # só rate limit
#   ./gate.sh --mode custom --blocked 0x000,0x604,0x611

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="${SCRIPT_DIR}"

# Configurações (herdadas do 1_up_environment.sh)
CARLA_FOLDER_NAME="${CARLA_FOLDER_NAME:-carla-0-9-15}"
CONDA_ENV_NAME="${CONDA_ENV_NAME:-n4s_env}"
DBC_PATH="${DBC_PATH:-data/carla.dbc}"
VCAN_IN="${VCAN_ATTACKER_CHANNEL:-vcan1}"
VCAN_OUT="${VCAN_CHANNEL:-vcan0}"

MODE="dos"
CUSTOM_BLOCKED=""
MAX_RATE=50

usage() {
    cat <<EOF
Uso: $0 [--mode <dos|handbrake|rate-only|custom>] [--blocked <ids>] [--max-rate <n>]

Opções:
  --mode dos         Bloqueia 0x000 (DoS). Default.
  --mode handbrake   Bloqueia 0x000 + 0x604 (DoS + spoofing do freio de mão).
  --mode rate-only   Sem blacklist; só rate limit.
  --mode custom      Usa --blocked para definir a lista de IDs.
  --blocked <ids>    Lista de IDs em hex separados por vírgula (usado com --mode custom).
  --max-rate <n>     Limite de msg/s por ID (default: 50).
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --mode) MODE="$2"; shift 2 ;;
        --blocked) CUSTOM_BLOCKED="$2"; shift 2 ;;
        --max-rate) MAX_RATE="$2"; shift 2 ;;
        *) echo "Argumento desconhecido: $1"; usage; exit 1 ;;
    esac
done

case "$MODE" in
    dos)       BLOCKED="0x000" ;;
    handbrake) BLOCKED="0x000,0x604" ;;
    rate-only) BLOCKED="" ;;
    custom)
        if [[ -z "$CUSTOM_BLOCKED" ]]; then
            echo "Erro: --mode custom requer --blocked <ids>"
            exit 1
        fi
        BLOCKED="$CUSTOM_BLOCKED"
        ;;
    *) echo "Modo inválido: $MODE"; usage; exit 1 ;;
esac

echo "=============================================="
echo "[experimento] Modo: ${MODE}"
echo "[experimento] Blacklist: ${BLOCKED:-<vazia>}"
echo "[experimento] Max rate/ID: ${MAX_RATE} msg/s"
echo "=============================================="

# --- 1) Verificação de dependências ---
if [[ ! -f "${PROJECT_ROOT}/${CARLA_FOLDER_NAME}/CarlaUE4.sh" ]]; then
    echo "[ERRO] Não encontrei ${CARLA_FOLDER_NAME}/CarlaUE4.sh em ${PROJECT_ROOT}"
    exit 1
fi
if [[ ! -f "${PROJECT_ROOT}/gateway.py" ]]; then
    echo "[ERRO] Não encontrei gateway.py em ${PROJECT_ROOT}"
    exit 1
fi

# --- 2) Limpar vcans antigos e pontes can-gw ---
echo "[experimento] Limpando vcans e pontes antigas..."
sudo -v # pede senha uma vez
sudo modprobe vcan
sudo ip link set down ${VCAN_OUT} 2>/dev/null || true
sudo ip link set down ${VCAN_IN} 2>/dev/null || true
sudo ip link delete ${VCAN_OUT} 2>/dev/null || true
sudo ip link delete ${VCAN_IN} 2>/dev/null || true

# --- 3) Criar vcans limpos (sem ponte!) ---
echo "[experimento] Criando vcans ${VCAN_OUT} e ${VCAN_IN}..."
sudo ip link add dev ${VCAN_OUT} type vcan
sudo ip link set up ${VCAN_OUT}
sudo ip link add dev ${VCAN_IN} type vcan
sudo ip link set up ${VCAN_IN}

# --- 4) Iniciar o CARLA ---
echo "[experimento] Iniciando CARLA (headless, low quality)..."
./${CARLA_FOLDER_NAME}/CarlaUE4.sh -RenderOffScreen -quality-level=Low -nosound 2>/dev/null &
CARLA_PID=$!

echo "[experimento] Aguardando CARLA inicializar (10s)..."
sleep 10

# --- 5) Iniciar os módulos do yes carla can ---
echo "[experimento] Iniciando CARLA_client_module.py..."
conda run -n "${CONDA_ENV_NAME}" python "${PROJECT_ROOT}/CARLA_client_module.py" --vcan "${VCAN_OUT}" &
CLIENT_PID=$!

echo "[experimento] Iniciando vehicle_controls_module.py..."
conda run -n "${CONDA_ENV_NAME}" python "${PROJECT_ROOT}/vehicle_controls_module.py" --dbc "${DBC_PATH}" --vcan "${VCAN_OUT}" &
CONTROLS_PID=$!

sleep 2

# --- 6) Iniciar o gateway ---
echo "[experimento] Iniciando gateway (${VCAN_IN} -> ${VCAN_OUT})..."
GATEWAY_ARGS=("--in" "${VCAN_IN}" "--out" "${VCAN_OUT}" "--max-rate" "${MAX_RATE}")
if [[ -n "$BLOCKED" ]]; then
    GATEWAY_ARGS+=("--blocked" "$BLOCKED")
fi

# Roda o gateway em background
python "${PROJECT_ROOT}/gateway.py" "${GATEWAY_ARGS[@]}" &
GATEWAY_PID=$!

echo "=============================================="
echo "[experimento] Ambiente Pronto!"
echo "  - CARLA PID: ${CARLA_PID}"
echo "  - Clientes PID: ${CLIENT_PID}, ${CONTROLS_PID}"
echo "  - Gateway PID: ${GATEWAY_PID}"
echo "  - Topologia: ${VCAN_IN} (atacante) --> gateway --> ${VCAN_OUT} (carro)"
echo ""
echo "Para testar, abra OUTRO terminal e rode o ataque:"
echo "Ex.:  python attacks.py --feature hand_brake --period 0.001"
echo ""
echo "Para encerrar tudo, pressione Ctrl+C."
echo "=============================================="

# --- 7) Trap para matar tudo ao sair ---
#
cleanup() {
    echo ""
    echo "[experimento] Encerrando processos gerenciados pelo gate.sh..."
    
    # Mata os processos que o gate.sh iniciou
    kill ${GATEWAY_PID} 2>/dev/null || true
    kill ${CONTROLS_PID} 2>/dev/null || true
    kill ${CLIENT_PID} 2>/dev/null || true
    kill ${CARLA_PID} 2>/dev/null || true
    
    # Dá um pequeno tempo para os processos encerrarem gracefully
    sleep 1
    
    # Chama o script do yes-carla-can para limpar o resto (vcans, carla órfão, etc)
    echo "[experimento] Chamando 2_down_environment.sh para limpeza profunda..."
    if [[ -f "${PROJECT_ROOT}/2_down_environment.sh" ]]; then
        bash "${PROJECT_ROOT}/2_down_environment.sh"
    else
        echo "[AVISO] 2_down_environment.sh não encontrado em ${PROJECT_ROOT}. Pulando limpeza profunda."
    fi
    
    echo "[experimento] Finalizado."
    exit 0
}
trap cleanup INT TERM

# Aguarda (o Ctrl+C vai disparar o trap)
wait
