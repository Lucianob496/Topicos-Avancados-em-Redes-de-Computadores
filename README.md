# Experimentos no YES, CARLA CAN

## Gateway
Com o YES, CARLA CAN ja funcionando, basta colocar dentro da pasta raiz os arquivos `experimento_gateway.sh` e `gateway.py` e na hora de rodar em vez de rodar com `1_up_environment.sh`, roda atraves do `experimento_gateway.sh`. o gateway fica entre o `vcan0` e `vcan1` (qualquer ataque direcionado ao `vcan1` vai passar no gateway)
![](image.png)
Para o gateway bloquear ataques que passem de 50 mensagens por segundo, basta rodar
```bash
./experimento_gateway.sh
```
Para bloquear messagens a partir do ID exato (ID do hand brake no exemplo)

```bash
./experimento_gateway.sh --mode custom --blocked 0x604
```
Com o gateway configurado para bloquear as mensagens de hand brake, você pode rodar o proprio modulo de spoofing de hand brake encontrado na [pagina do git do YES, CARLA CAN](https://github.com/luigiluz/yes-carla-can#experiment-1--hand-brake-spoofing-attack).

```bash
conda run --no-capture-output -n n4s_env python3 cyberattacks_module.py --feature hand_brake --period 0.001
```

O arquivo `grafico.py` gera um grafico em tempo real por 15 segundos do comportamento do `vcan0` e `vcan1` em relação ao ataque de spoofing de hand brake e salva em um arquivo

## Man-in-the-Middle

O experimento do Man-in-the-Middle funciona da mesma forma, basta colocar dentro da pasta raiz do yes-carla-can os arquivos `experimento_mitm.sh` e `mitm.py`, em um terminal iniciar o simulador com
```bash
./experimento_mitm.sh
```
Este script cria os barramentos `vcan0` para o condutor, `vcan2` para o carro.

Em outro terminal
```bash
python3 mitm.py
```
Esse script cria a ponte entre o `vcan0` e `vcan2`, agora o carro consegue se mover, apertando ENTER no terminal onde esta rodando o `mitm.py` ativa o modo ativo do MitM que reescreve o payload das mensagens de freio (0x601 e 0x604) em zeros e mantendo os IDs originais


### Sniffing

Mostra todas as mensagens do `vcan0`, pode ser iniciado de qualquer pasta

### Injection

Script simples de injection que pode ser iniciado de qualquer pasta, o script injeta mensagens diretamente no `vcan1`. Pode ser usado junto com o gateway que vai bloquear qualquer ataque que passe de 50 mensagens por segundo no `vcan1` ou que tenha ID especifico. Esse script esta injetando mensagens com `ID=0x600` que é o ID do acelerador.

#### Credits
https://github.com/luigiluz/yes-carla-can
