# Atividade individual 2 · Mensageria — Rota Vital

Infraestrutura de Software · ADS · CESAR School · 2026.2
Aluno: Felipe Franca Alves de Lima

Comunicação assíncrona com fila compatível com o Amazon SQS: um **produtor** publica 21 pedidos de
guia de transporte (20 válidos + 1 inválido) e **consumidores** retiram, processam e só então
confirmam (apagam) cada mensagem.

## Caminho escolhido

**Caminho A — ElasticMQ local**, rodando como **JAR com Java** em vez do container Docker.

Nesta máquina não tenho Docker (mesmo motivo da Atividade 1). O ElasticMQ publica, em cada release
no GitHub, o servidor completo como um único `.jar` (`elasticmq-server-all-<versão>.jar`); é o mesmo
servidor da imagem `softwaremill/elasticmq-native`, com a mesma API do SQS na mesma porta 9324. Tenho
Java instalado, então bastou `java -jar`. O resto (AWS CLI, boto3, `--endpoint-url
http://localhost:9324`, os códigos do produtor e do consumidor) é idêntico ao enunciado.

| Ferramenta | Versão |
|---|---|
| ElasticMQ (server-all JAR) | 1.7.1 |
| Java | OpenJDK 25.0.5 (Temurin) |
| AWS CLI | 1.44.87 (instalada via `pip install awscli` no `.venv`; a v2 não sai pelo pip) |
| boto3 | 1.42.59 |
| Python | 3.9.6 (o do macOS; o código não depende do 3.12) |

## Arquivos

```
mensageria/
├── comum.py         cria o cliente SQS (ElasticMQ por padrão; FILA e SQS_ENDPOINT por variável de ambiente)
├── produtor.py      publica 20 pedidos válidos + 1 sem requisicaoId
├── consumidor.py    long polling, processa e só depois apaga; imprime hora e PID
└── bin/             o JAR do ElasticMQ (baixado, fora do git)
scripts/rodar-mensageria.sh    roda tudo (fila, 1 consumidor, 2 consumidores, DLQ) e grava as evidências
scripts/gerar-prints.py        gera os PNG a partir dos .txt
evidencias/mensageria/         saídas (.txt) e prints (.png)
```

O produtor e o consumidor são os do enunciado. As diferenças: o cliente boto3 foi para `comum.py`
(para trocar a fila por `FILA=...` sem duplicar código e para o Caminho B bastar `SQS_ENDPOINT=""`), e
o consumidor imprime o **horário** em cada linha, para dar para ver o intervalo de 15 s da reentrega.

## Como rodar

```bash
# 1. Dependências (na raiz do repositório)
python3 -m venv .venv
.venv/bin/pip install boto3 awscli pillow
mkdir -p mensageria/bin
curl -L -o mensageria/bin/elasticmq-server-all-1.7.1.jar \
  https://github.com/softwaremill/elasticmq/releases/download/v1.7.1/elasticmq-server-all-1.7.1.jar
```

```bash
# 2. Terminal 1 — sobe a fila (equivale ao `docker run ... softwaremill/elasticmq-native`)
java -jar mensageria/bin/elasticmq-server-all-1.7.1.jar
```

```bash
# 3. Terminal 2 — cria a fila com visibility timeout de 15 s
source .venv/bin/activate
export AWS_ACCESS_KEY_ID=x AWS_SECRET_ACCESS_KEY=x AWS_DEFAULT_REGION=us-east-1
aws sqs create-queue --queue-name guias --attributes VisibilityTimeout=15 \
  --endpoint-url http://localhost:9324
```

```bash
# 4. Passo 5.1 — um consumidor (terminal 2) e o produtor (terminal 3)
cd mensageria && python consumidor.py
cd mensageria && python produtor.py
```

```bash
# 5. Passo 5.2 — Ctrl+C em tudo, limpar a fila e abrir DOIS terminais com o consumidor
aws sqs purge-queue --queue-url http://localhost:9324/000000000000/guias --endpoint-url http://localhost:9324
cd mensageria && python consumidor.py      # terminal A
cd mensageria && python consumidor.py      # terminal B
cd mensageria && python produtor.py        # terminal C
```

```bash
# 6. Opcional — DLQ: a inválida vai para guias-mortas depois de 3 recebimentos
aws sqs create-queue --queue-name guias-mortas --endpoint-url http://localhost:9324
aws sqs create-queue --queue-name guias-com-dlq --endpoint-url http://localhost:9324 --attributes \
  '{"VisibilityTimeout":"15","RedrivePolicy":"{\"deadLetterTargetArn\":\"arn:aws:sqs:us-east-1:000000000000:guias-mortas\",\"maxReceiveCount\":\"3\"}"}'
cd mensageria && FILA=guias-com-dlq python consumidor.py
cd mensageria && FILA=guias-com-dlq python produtor.py
```

Ou tudo de uma vez, gerando as evidências (leva ~3 min):

```bash
./scripts/rodar-mensageria.sh
```

```bash
.venv/bin/python scripts/gerar-prints.py mensageria
```

**Caminho B (SQS de verdade):** com a fila criada no console e as chaves configuradas por
`aws configure`, basta `SQS_ENDPOINT="" AWS_REGION=<região> python consumidor.py` (idem para o
produtor). Não executei esse caminho.

## Resultados observados

### Fila no ar ([print](../evidencias/mensageria/01-fila.png), [saída](../evidencias/mensageria/01-fila.txt))

ElasticMQ 1.7.1 subiu na porta 9324; `create-queue` devolveu
`http://localhost:9324/000000000000/guias` e `get-queue-attributes` confirmou `VisibilityTimeout: 15`.

### Passo 5.1 — um consumidor ([print](../evidencias/mensageria/02-um-consumidor.png), [saída](../evidencias/mensageria/02-um-consumidor.txt))

As 20 guias (`G-R-001` a `G-R-020`) foram geradas pelo mesmo PID, na ordem, em duas levas de 10
(`MaxNumberOfMessages=10`). A mensagem inválida falhou e voltou **a cada 15 segundos** com o contador
subindo:

```
22:04:38 33731 falhou; volta para a fila: mensagem sem requisicaoId {'ApproximateReceiveCount': '1'}
22:04:53 33731 falhou; volta para a fila: mensagem sem requisicaoId {'ApproximateReceiveCount': '2'}
22:05:08 33731 falhou; volta para a fila: mensagem sem requisicaoId {'ApproximateReceiveCount': '3'}
22:05:23 33731 falhou; volta para a fila: mensagem sem requisicaoId {'ApproximateReceiveCount': '4'}
```

### Passo 5.2 — dois consumidores ([print](../evidencias/mensageria/03-dois-consumidores.png), [saída](../evidencias/mensageria/03-dois-consumidores.txt))

| Consumidor | Guias geradas |
|---|---|
| PID 33790 (terminal A) | 10 — R-002, 004, 006, 008, 010, 012, 014, 016, 018, 020 |
| PID 33792 (terminal B) | 10 — R-003, 005, 007, 009, 011, 013, 015, 017, 019 e **R-001 só 15 s depois** |

- O trabalho se dividiu meio a meio, praticamente alternando uma mensagem para cada consumidor
  (pares num, ímpares no outro). Nenhuma guia saiu duplicada.
- A **ordem global não foi mantida**: cada consumidor processou a sua parte em ordem crescente, mas
  as duas saídas se intercalam, e a `R-001`, a primeira publicada, foi a última processada.
- A inválida também passou pelos dois: recebimentos 1 e 2 no B, 3 no A.
- Por que a `R-001` atrasou 15 s (aconteceu igual nas duas rodadas): o consumidor do Passo 5.1 foi
  encerrado no meio de um long polling (`WaitTimeSeconds=10`). O pedido de leitura dele continuou
  aberto no servidor e recebeu a `R-001` assim que ela foi publicada — mas o processo já tinha morrido,
  então ninguém a processou nem apagou. Ela ficou invisível pelo visibility timeout e voltou para a
  fila 15 s depois, quando o consumidor B a pegou. É a entrega "pelo menos uma vez" na prática: a
  mensagem entregue a um consumidor que caiu não se perde.

### Opcional — DLQ ([print](../evidencias/mensageria/04-dlq.png), [saída](../evidencias/mensageria/04-dlq.txt))

Fila `guias-com-dlq` com `RedrivePolicy` apontando para `guias-mortas` e `maxReceiveCount = 3`. As 20
guias saíram; a inválida falhou nos recebimentos 1, 2 e 3 (22:06:10, 22:06:25, 22:06:40) e não voltou
uma quarta vez: a fila original ficou com 0 mensagens e a inválida apareceu em `guias-mortas`
(`ApproximateReceiveCount: 4` porque a leitura pela CLI conta como mais um recebimento).

## Respostas

> Rascunho a partir dos meus resultados — revisar com as minhas palavras antes da entrega.

**1. Por que o consumidor só apaga a mensagem depois de processar? O que aconteceria se apagasse
antes?**

Porque o `delete_message` é a confirmação de que o trabalho foi feito. Enquanto a mensagem não é
apagada, a fila continua responsável por ela: se o consumidor quebrar, travar ou a guia não puder ser
gerada, a mensagem volta depois do visibility timeout e alguém tenta de novo. Foi o que aconteceu com
a mensagem inválida (voltou 4 vezes) e com a `R-001` entregue ao consumidor que já tinha sido
encerrado. Se apagasse antes de processar, qualquer falha no meio do caminho faria o pedido sumir:
a fila já teria esquecido a mensagem e a guia nunca seria gerada, sem nenhum erro visível — no Rota
Vital, uma requisição de bolsa de sangue sem transporte.

**2. Com dois consumidores, como as mensagens se dividiram? A ordem foi mantida? O que a
documentação do SQS diz sobre ordem nas filas padrão?**

Dividiram meio a meio: 10 guias para cada PID, quase alternadas (um ficou com as pares, o outro com
as ímpares), e cada mensagem foi processada por um só. A ordem não foi mantida: cada consumidor
processou a sua parte em ordem, mas no conjunto elas se intercalaram, e a `R-001` foi a última a ser
processada. A documentação do SQS diz que a fila padrão faz **best-effort ordering**: em geral entrega
na ordem em que as mensagens foram enviadas, mas não garante, e às vezes entrega mais de uma cópia.
Quem precisa de ordem estrita e processamento exatamente uma vez usa fila **FIFO** (com
`MessageGroupId`), pagando com menor vazão. No SQS de verdade, que é distribuído, a divisão entre os
consumidores seria bem menos certinha do que a alternância que vi no ElasticMQ.

**3. A fila padrão garante entrega pelo menos uma vez, e a mesma mensagem pode chegar duas vezes. O
que isso exige do consumidor? Como vocês o tornariam idempotente?**

O consumidor tem que ser **idempotente**: processar a mesma mensagem duas vezes precisa ter o mesmo
efeito que processar uma. Sem isso, uma reentrega (por exemplo, o consumidor gera a guia mas cai antes
do `delete_message`) gera duas guias e dois transportes para a mesma requisição. Como eu faria: usar o
`requisicaoId` como chave única. Antes de gerar a guia, gravar `requisicaoId` numa tabela com
restrição de unicidade (ou um `PutItem` condicional no DynamoDB, `attribute_not_exists`); se a chave
já existe, a guia já foi gerada — só apago a mensagem e sigo. O número da guia também é derivado da
requisição (`G-` + `requisicaoId`), então gerar de novo daria a mesma guia, não uma nova. Efeitos
externos (avisar o motorista) só depois de registrar, e também verificando a chave.

**4. Expliquem o visibility timeout com o que viram na mensagem inválida. Para que serve uma DLQ?**

Quando um consumidor recebe uma mensagem, ela não sai da fila: fica **invisível** para os outros
consumidores durante o visibility timeout (15 s aqui). Se ele apagar nesse tempo, acabou; se não
apagar, ela volta a ficar visível e é entregue de novo. A inválida mostrou isso direitinho: recebida
às 22:04:38, falhou, não foi apagada, reapareceu às 22:04:53, 22:05:08 e 22:05:23 — exatamente de
15 em 15 s — com o `ApproximateReceiveCount` subindo 1, 2, 3, 4. Sem limite, isso continuaria para
sempre (até a retenção da fila, 4 dias), gastando processamento com uma mensagem que nunca vai dar
certo (uma *poison message*). A **DLQ** resolve isso: depois de `maxReceiveCount` tentativas a fila
move a mensagem para uma fila separada, tirando ela do caminho e guardando para alguém analisar,
corrigir e reenviar (redrive). No meu teste, com `maxReceiveCount = 3`, a inválida falhou 3 vezes e
foi parar em `guias-mortas`.

**5. No Rota Vital, qual a diferença entre o hospital chamar a emissão de guia diretamente
(síncrono) e passar por uma fila (assíncrono)? O que se ganha e o que se perde?**

No **síncrono**, o sistema do hospital chama o serviço de guias e fica esperando a resposta: se o
serviço estiver fora do ar, lento ou sobrecarregado, o hospital recebe erro ou timeout e tem que
tentar de novo por conta própria; os dois sistemas precisam estar de pé ao mesmo tempo. Em troca, a
resposta é imediata: o hospital já sai com o número da guia ou com o erro de validação na hora.

Com a **fila**, o hospital só publica o pedido e segue; a guia é gerada quando um consumidor pegar a
mensagem. **Ganha-se:** desacoplamento (o emissor de guias pode cair ou ser atualizado sem perder
pedidos — eles esperam na fila), absorção de picos (uma emergência com muitas requisições vira fila,
não erro), escala horizontal simples (foi só abrir mais um consumidor e o trabalho dividiu) e
reprocessamento automático de falhas, com DLQ para o que não tem jeito. **Perde-se:** a resposta
imediata (o hospital precisa de outro canal para saber que a guia saiu — notificação, consulta de
status, um evento de volta), ordem garantida, a garantia de "exatamente uma vez" (o consumidor tem que
ser idempotente) e simplicidade: tem mais uma peça para operar e monitorar, e erros de validação, como
a mensagem sem `requisicaoId`, só aparecem depois, longe de quem enviou. Para um pedido urgente, eu
validaria os dados de forma síncrona na entrada (responder 400 na hora) e deixaria a emissão da guia
assíncrona.

## Uso de IA

Usei o Claude Code (Anthropic) como apoio para montar o script que roda os experimentos e gera as
evidências, para encontrar a alternativa sem Docker (JAR do ElasticMQ) e para organizar este README.
Validei rodando todos os passos na minha máquina e conferindo as saídas em `evidencias/mensageria/`.
Declaração conforme PO-CESAR-021.

## Vídeo

Link do vídeo (até 3 min): _adicionar_
