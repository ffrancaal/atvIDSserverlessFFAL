"""Consumidor: retira até 10 mensagens por vez, processa e só então apaga.

Se processar() lança exceção, a mensagem NÃO é apagada: ela fica invisível durante o
visibility timeout (15 s) e depois volta para a fila, com ApproximateReceiveCount maior.
"""
import json
import os
import time

from comum import FILA, cliente

sqs = cliente()
url = sqs.get_queue_url(QueueName=FILA)["QueueUrl"]


def agora():
    return time.strftime("%H:%M:%S")


def processar(pedido):
    if "requisicaoId" not in pedido:
        raise ValueError("mensagem sem requisicaoId")
    print(agora(), os.getpid(), "guia G-" + pedido["requisicaoId"], pedido.get("hospital"), flush=True)


print(agora(), os.getpid(), "consumidor ouvindo a fila", url, flush=True)
while True:
    resp = sqs.receive_message(
        QueueUrl=url, MaxNumberOfMessages=10, WaitTimeSeconds=10,
        MessageSystemAttributeNames=["ApproximateReceiveCount"])
    for m in resp.get("Messages", []):
        try:
            processar(json.loads(m["Body"]))
            # só apaga depois que o processamento deu certo (confirmação)
            sqs.delete_message(QueueUrl=url, ReceiptHandle=m["ReceiptHandle"])
        except Exception as e:
            print(agora(), os.getpid(), "falhou; volta para a fila:", e, m.get("Attributes"), flush=True)
