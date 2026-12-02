#!/usr/bin/env bash
# Atividade 2 (mensageria): sobe o ElasticMQ, cria as filas e roda os experimentos do Passo 5
# e do opcional de DLQ, gravando as saídas em evidencias/mensageria/*.txt.
# Uso (na raiz do repositório): ./scripts/rodar-mensageria.sh
set -u
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$RAIZ"
PY="$RAIZ/.venv/bin/python"
export PATH="$RAIZ/.venv/bin:$PATH" PYTHONWARNINGS=ignore
AWS=aws
JAR="$RAIZ/mensageria/bin/elasticmq-server-all-1.7.1.jar"
EV="$RAIZ/evidencias/mensageria"
EP="--endpoint-url http://localhost:9324"
export AWS_ACCESS_KEY_ID=x AWS_SECRET_ACCESS_KEY=x AWS_DEFAULT_REGION=us-east-1
mkdir -p "$EV"

cmd() { echo "\$ $*"; "$@" 2>&1; }

# ---------- Passo 2: sobe a fila ----------
java -jar "$JAR" > "$EV/elasticmq-servidor.log" 2>&1 &
SERVIDOR=$!
trap 'kill $SERVIDOR 2>/dev/null' EXIT
until curl -s -o /dev/null http://localhost:9324/; do sleep 0.5; done

{
  echo "===== Passo 2 · ElasticMQ no ar e fila 'guias' criada ====="
  echo "\$ java -jar mensageria/bin/elasticmq-server-all-1.7.1.jar   (pid $SERVIDOR)"
  grep -m1 -iE "started|ElasticMQ server" "$EV/elasticmq-servidor.log"
  echo "\$ java -version"; java -version 2>&1 | head -1
  echo "\$ aws --version"; $AWS --version 2>&1
  cmd $AWS sqs create-queue --queue-name guias --attributes VisibilityTimeout=15 $EP
  cmd $AWS sqs get-queue-attributes --queue-url http://localhost:9324/000000000000/guias \
      --attribute-names VisibilityTimeout ApproximateNumberOfMessages $EP
} > "$EV/01-fila.txt"

roda_consumidor() {  # $1 = arquivo de saída, $2 = fila
  ( cd mensageria && FILA="$2" exec "$PY" -u consumidor.py ) > "$1" 2>&1 &
  echo $!
}

# ---------- Passo 5.1: um consumidor ----------
C1=$(roda_consumidor "$EV/.c1.txt" guias); sleep 2
( cd mensageria && "$PY" produtor.py ) > "$EV/.p1.txt" 2>&1
sleep 50; kill $C1
{
  echo "===== Passo 5.1 · um consumidor (visibility timeout = 15 s) ====="
  echo "\$ python produtor.py"; cat "$EV/.p1.txt"
  echo "\$ python consumidor.py"; cat "$EV/.c1.txt"
} > "$EV/02-um-consumidor.txt"

# limpa a mensagem inválida que ficou na fila
$AWS sqs purge-queue --queue-url http://localhost:9324/000000000000/guias $EP
sleep 1

# ---------- Passo 5.2: dois consumidores ----------
CA=$(roda_consumidor "$EV/.ca.txt" guias)
CB=$(roda_consumidor "$EV/.cb.txt" guias); sleep 2
( cd mensageria && "$PY" produtor.py ) > "$EV/.p2.txt" 2>&1
sleep 35; kill $CA $CB
{
  echo "===== Passo 5.2 · dois consumidores na mesma fila ====="
  echo "\$ python produtor.py"; cat "$EV/.p2.txt"
  echo "\$ python consumidor.py   # terminal A"; cat "$EV/.ca.txt"
  echo "\$ python consumidor.py   # terminal B"; cat "$EV/.cb.txt"
  echo "===== resumo ====="
  for f in ca cb; do
    pid=$(awk 'NR==1{print $2}' "$EV/.$f.txt")
    echo "PID $pid: $(grep -c ' guia G-' "$EV/.$f.txt") guias -> $(grep -o 'G-R-[0-9]*' "$EV/.$f.txt" | tr '\n' ' ')"
  done
} > "$EV/03-dois-consumidores.txt"
$AWS sqs purge-queue --queue-url http://localhost:9324/000000000000/guias $EP

# ---------- Opcional: DLQ com maxReceiveCount = 3 ----------
{
  echo "===== Opcional · fila de mensagens mortas (DLQ), maxReceiveCount = 3 ====="
  cmd $AWS sqs create-queue --queue-name guias-mortas $EP
  cmd $AWS sqs create-queue --queue-name guias-com-dlq $EP --attributes \
    '{"VisibilityTimeout":"15","RedrivePolicy":"{\"deadLetterTargetArn\":\"arn:aws:sqs:us-east-1:000000000000:guias-mortas\",\"maxReceiveCount\":\"3\"}"}'
  cmd $AWS sqs get-queue-attributes --queue-url http://localhost:9324/000000000000/guias-com-dlq \
      --attribute-names VisibilityTimeout RedrivePolicy $EP
} > "$EV/04-dlq.txt"
CD=$(roda_consumidor "$EV/.cd.txt" guias-com-dlq); sleep 2
( cd mensageria && FILA=guias-com-dlq "$PY" produtor.py ) > "$EV/.pd.txt" 2>&1
sleep 55; kill $CD
{
  echo "\$ FILA=guias-com-dlq python produtor.py"; cat "$EV/.pd.txt"
  echo "\$ FILA=guias-com-dlq python consumidor.py"; cat "$EV/.cd.txt"
  echo "===== depois de 3 recebimentos a inválida foi para guias-mortas ====="
  cmd $AWS sqs get-queue-attributes --queue-url http://localhost:9324/000000000000/guias-com-dlq \
      --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible $EP
  cmd $AWS sqs receive-message --queue-url http://localhost:9324/000000000000/guias-mortas \
      --attribute-names ApproximateReceiveCount $EP
} >> "$EV/04-dlq.txt"

rm -f "$EV"/.c?.txt "$EV"/.p?.txt "$EV"/.cd.txt "$EV"/.pd.txt
echo "pronto: $(ls "$EV")"
