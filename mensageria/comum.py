"""Cliente SQS compartilhado pelo produtor e pelos consumidores.

Por padrão aponta para o ElasticMQ local (Caminho A). Para usar o Amazon SQS de verdade
(Caminho B), basta definir SQS_ENDPOINT="" e AWS_REGION com a região da fila; as chaves
vêm do `aws configure`, nunca do código.
"""
import os

import boto3

ENDPOINT = os.environ.get("SQS_ENDPOINT", "http://localhost:9324")
FILA = os.environ.get("FILA", "guias")


def cliente():
    if ENDPOINT:
        return boto3.client(
            "sqs", endpoint_url=ENDPOINT, region_name="us-east-1",
            aws_access_key_id="x", aws_secret_access_key="x")
    return boto3.client("sqs", region_name=os.environ.get("AWS_REGION", "us-east-1"))
