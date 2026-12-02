"""Produtor: publica 20 pedidos válidos e 1 inválido (sem requisicaoId) na fila."""
import json

from comum import FILA, cliente

sqs = cliente()
url = sqs.get_queue_url(QueueName=FILA)["QueueUrl"]
for i in range(1, 21):
    pedido = {"requisicaoId": f"R-{i:03d}", "hospital": "H-Recife"}
    sqs.send_message(QueueUrl=url, MessageBody=json.dumps(pedido))
sqs.send_message(QueueUrl=url, MessageBody=json.dumps({"hospital": "H-Recife"}))
print(f"21 mensagens enviadas para {url}")
