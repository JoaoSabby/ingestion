# gpc.ingestion: Plano de produção

Versão 6.2 · 08/12/2026

## 1. Objetivo e escopo

O `gpc.ingestion` faz a importação mensal de todas as tabelas contidas nos dois ZIPs do mês (`bdqv01` e `bdqv02`) para o Oracle (schema `BDQ`), passando por stage, padronização e validação no DuckDB.

**Fora do escopo:** reprocessamento, carga ou recarga de uma tabela isolada, criação de tabelas no Oracle, coluna nova no TXT, colunas derivadas, versionamento de tabela e exportação de linhagem. Esses casos terão rotinas próprias.

**Premissas**

- Toda tabela carregada já existe no Oracle, com partição, compressão, constraints e PK definidas.
- Os meses são consecutivos: cada execução carrega o mês seguinte ao último concluído.
- Os registros das tabelas de origem nunca são alterados nem apagados, só acrescentados. A carga só insere: não há `UPDATE` nem `DELETE` sobre tabelas de dados, e uma linha já carregada não é comparada com a nova (a chave basta).

**Princípios**

- **Regra fundamental:** processo enxuto e intuitivo, organizado em fases, etapas e passos encadeados de forma harmônica, com um fluxo que se explica sozinho. Robusto, seguro e eficiente: importação rápida, preparada para interrupções e reiniciável sem prejuízo.
- Uma regra para cada coisa.
- Erro em uma tabela não para as outras: é capturado e registrado no passo em que ocorreu.
- Na reexecução, cada tabela continua do passo em que parou. Passos concluídos não são refeitos.
- Todo passo que grava fora do store pode ser repetido sem duplicar dados.
- SQL curto, um template por ação. O R só orquestra.
- Todo SQL roda pela `DuckdbConnection()`. O Oracle é acessado pelos catálogos `ora` e `ora_bulk`. O projeto não usa `ConexaoDB()`.
- Funções reutilizáveis ficam em `gpc.gerais/Funcoes`. Funções exclusivas do ingestion começam com `Ingestion`.
- Nenhum nome do banco em objetos, código ou dados de teste.

## 2. Ambiente de destino

O servidor de produção recebe o projeto só por `git clone`. A execução não instala nem baixa nada: o servidor não tem acesso à internet, exceto ao GitHub.

| Item | Estado no servidor |
| --- | --- |
| R | 4.6.1 com todos os pacotes usados (`targets`, `tarchetypes`, `autometric`, `duckdb`, `DBI`, `digest`, `zip`, `cli`), compilados com Intel oneAPI 2026.2.1 (`-march=cascadelake -mtune=cascadelake -O3`) |
| DuckDB | 2.0.1 com as extensões `oracle`, `oraduck` e `encodings`, compiladas da mesma forma |
| Servidor quack | em funcionamento, com os catálogos abaixo |
| `gpc.gerais` | `DuckdbConnection()`, `DuckdbExecute()`, `DuckdbGetQuery()`, `TemplateRead()`, `TemplateRender()` e `duckdb_client_startup.sql`, testados |

| Catálogo | O que é | Uso no ingestion |
| --- | --- | --- |
| `im` | em memória, pelo quack; catálogo em que a conexão abre | nenhum; nada é gravado nele |
| `dk` | DuckDB nativo, pelo quack (schema `dk.main`) | tabelas de trabalho e tabela conformada |
| `ora` | Oracle pela extensão `oracle` | tabelas `DI_*`, dicionário e comandos Oracle |
| `ora_bulk` | Oracle pelo `oraduck` (secret usado em `CONNECTION`) | `COPY` em direct path para a `_LOAD` |

Todo nome de tabela no SQL leva o catálogo (`dk.main.TABELA`, `ora.BDQ.TABELA`). Sem catálogo, o DuckDB usa `im`.

## 3. Termos e normas

| Conceito | Termo adotado | Referência |
| --- | --- | --- |
| Fase | estágio do ciclo de vida: Ingestion, Transformation, Serving; Orchestration para a execução | Reis & Housley (2022) |
| Etapa | gerúndio do componente de ETL: Extracting, Staging, Cleansing, Conforming, Loading; Reconciling para a conferência | Kimball & Caserta (2004); BCBS 239, princípio 3 |
| Passo | um `tar_target` por tabela, verbo + objeto em inglês e maiúsculas (`LOAD_STEP`); unidade de registro e retomada | ISO/IEC 11179-5; OpenLineage (job e run) |
| Unidade de registro e retomada | passo, identificado por `LOAD_STEP` (verbo + objeto, em inglês, maiúsculas) | ISO/IEC 11179-5 |
| Estado do passo | `START`, `COMPLETE`, `FAIL` | OpenLineage (run states) |
| Estado da execução | `RUNNING` (em aberto), `COMPLETE` | OpenLineage (run states) |
| Nome das tabelas de controle | `DI_LOAD_*` (domínio + escopo + objeto) | ISO/IEC 11179-5 |
| Identificador | UUIDv7, gerado pelo `uuidv7()` do DuckDB | RFC 9562 |
| Data de referência | primeiro dia do mês (`YYYY-MM-01`) | ISO 8601 |
| Instantes | `TIMESTAMP WITH TIME ZONE` | RFC 3339 |
| Linha rejeitada | não conformidade | ISO 9000:2015 |
| Tipos de validação | completude (NOT_NULL); exatidão sintática (DATA_TYPE, MAX_LENGTH, ENCODING); consistência (CHECK, PRIMARY_KEY) | ISO/IEC 25012 |
| Conferência de contagens | reconciliação | BCBS 239, princípio 3 |
| Nome qualificado | `catalogo.schema.tabela` (ex.: `dk.main.TST_CONTA_STAGE`) | ISO/IEC 9075 |
| Tag de template | `tag_` + snake_case em inglês | skill `padroes` |
| Telemetria | consumo de CPU e memória por passo | `autometric` no `targets` |

## 4. Estrutura e caminhos

```text
/soft/bdq/link/ufrgs/
├── gpc.ingestion/
│   ├── _Main.R             # acha o mes, aponta o store e executa o pipeline
│   ├── _targets.R          # pipeline: um tar_map com os passos de cada tabela
│   ├── Funcoes/            # funcoes exclusivas do ingestion (prefixo Ingestion)
│   ├── gpc.gerais/Funcoes/ # funcoes gerais novas, a levar para gpc.gerais
│   ├── gpc.templates/      # templates SQL do ingestion, a levar para gpc.templates
│   ├── Sources/            # DDL das tabelas DI_*, executado uma vez
│   ├── SandBox/            # scripts de verificacao do ambiente
├── gpc.gerais/Funcoes/     # funcoes reutilizaveis por todos os projetos
└── gpc.templates/          # templates SQL (*.sql.template), lidos por TemplateRead()
```

As pastas `gpc.gerais/Funcoes/` e `gpc.templates/` do repositório têm o mesmo nome do destino. Os templates precisam estar em `R_DIR_TEMPLATE`; as funções gerais novas são carregadas também da pasta do repositório.

| Arquivo no ZIP do lote | Regra |
| --- | --- |
| TXT | `<TABLE_CODE>.txt`, campos separados por `;`, sem cabeçalho |
| Layout | nome iniciado por `<TABLE_CODE>` e contendo `layout`, com cabeçalho; a primeira coluna traz o nome de cada campo, na ordem do TXT |

| Item | Caminho ou regra |
| --- | --- |
| ZIPs de entrada | `/soft/bdq/data/Entrada/extratoresantigos/bdqvNN_YYYYMM01.zip` (NN = lote 01 ou 02) |
| Store do `targets` | `/soft/bdq/data/ufrgs/gpc.ingestion/YYYYMM` (um por mês) |
| Arquivos extraídos | `<store>/extract/` (removidos no fechamento) |
| Telemetria | `<store>/telemetry/` |
| Backup dos ZIPs | `/soft/bdq/backup/csv/YYYYMM01/` |
| Templates | `R_DIR_TEMPLATE` = `/soft/bdq/link/ufrgs/gpc.templates` |
| Oracle | tudo no schema `BDQ` |

**Regra de nomes de função**

| Padrão | Uso | Exemplo |
| --- | --- | --- |
| `Duckdb*` | genérica, executa na `DuckdbConnection()` | `DuckdbExecute()`, `DuckdbOracleExecute()` |
| Nome comum | genérica, sem conexão | `FileSha256()`, `TemplateRender()` |
| `Ingestion*` | exclusiva do ingestion; uma por passo | `ExtractTxt()` |

As funções `Ingestion*` não abrem conexão. Quando precisam de SQL, chamam `Duckdb*`.

## 5. Data de referência

`FindReferenceDate()` decide o mês em `DI_LOAD_RUN`:

1. Execução em aberto (`RUNNING`): o mês dela. É uma reexecução.
2. Senão, última execução `COMPLETE`: o mês seguinte. Ex.: última `2026-11-01`, próxima `2026-12-01`.
3. Senão (nenhum registro): o mês mais antigo com ZIPs na entrada.

Os dois ZIPs do mês escolhido precisam estar na entrada. Se faltar algum, a execução para com aviso, sem abrir registro. ZIPs de meses posteriores ficam na entrada para as próximas execuções. Só existe uma execução em aberto por vez.

## 6. Fases, etapas e passos

A execução abre e fecha na fase Orchestration. Entre as duas, cada tabela passa pelas fases Ingestion, Transformation e Serving, cada uma com duas etapas de dois passos. Cada passo é um `tar_target` por tabela (`<passo>_<TABLE_CODE>`, em minúsculas) e uma função `Ingestion*`.

**Modos de carga** (`LOAD_MODE`): `DATA_REFERENCIA` grava o retrato mensal em uma partição nova; `PRIMARY_KEY` insere só as chaves novas. O nome do modo é o campo que decide o que é novo; a chave primária existe nos dois modos e valida duplicatas e a reconciliação R4.

| Fase | Etapa | Passo (`LOAD_STEP`) | Função | Tarefa | Grava |
| --- | --- | --- | --- | --- | --- |
| Orchestration | Running | `START_RUN` | `StartRun()` | Abrir a execução do mês em `DI_LOAD_RUN`, ou reabrir a que está em aberto | `DI_LOAD_RUN` |
| Ingestion | Extracting | `EXTRACT_TXT` | `ExtractTxt()` | Extrair o TXT do ZIP do lote; calcular hash e tamanho; recusar arquivo de tabela no modo DATA_REFERENCIA já carregado em outro mês | `extract/` |
| Ingestion | Extracting | `EXTRACT_LAYOUT` | `ExtractLayout()` | Extrair o layout do ZIP do lote | `extract/` |
| Ingestion | Staging | `READ_LAYOUT` | `ReadLayout()` | Ler os nomes das colunas, na ordem do TXT | store |
| Ingestion | Staging | `STAGE_TXT` | `StageTxt()` | Importar cada linha física do TXT, com o número da linha, a quantidade de campos e as colunas em `VARCHAR`; ler em UTF-8 e, com byte inválido, reler o arquivo em CP1252; conferir R1 | `dk.main.<T>_STAGE` |
| Transformation | Cleansing | `CLEANSE_STAGE` | `CleanseStage()` | Higienizar e padronizar em `VARCHAR`: espaços, texto vazio como `NULL`, caracteres de controle | `dk.main.<T>_CLEAN` |
| Transformation | Cleansing | `READ_CONSTRAINTS` | `ReadConstraints()` | Ler do dicionário Oracle os tipos, tamanhos, NOT NULL, CHECKs e a PK | store |
| Transformation | Conforming | `VALIDATE_STAGE` | `ValidateStage()` | Aplicar as regras sobre a view tipada; gravar as não conformidades; conferir R2 | `dk.main.<T>_AUDIT`, `DI_LOAD_AUDIT` |
| Transformation | Conforming | `CONFORM_TABLE` | `ConformTable()` | Gravar só as linhas sem `ERROR`, já com os tipos do Oracle | `dk.main.<T>` |
| Serving | Loading | `COPY_LOAD` | `CopyLoad()` | Recriar a `_LOAD` vazia e sem índices, copiar as linhas válidas em direct path (oraduck) e conferir a contagem. PRIMARY_KEY: contar as chaves que já existem na tabela final | `BDQ.<T>_LOAD` |
| Serving | Loading | `INSERT_TABLE` | `InsertTable()` | DATA_REFERENCIA: inserir se a partição do mês estiver vazia. PRIMARY_KEY: abrir a tabela para escrita e inserir só as chaves novas. Conferir R3 | `BDQ.<T>` |
| Serving | Reconciling | `RECONCILE_TABLE` | `ReconcileTable()` | Conferir R4: nenhuma linha da `_LOAD` falta na tabela final, pela PK | `DI_LOAD_MANIFEST` |
| Serving | Reconciling | `SEAL_TABLE` | `SealTable()` | Com a reconciliação aprovada: DATA_REFERENCIA, renomear a partição e deixá-la `READ ONLY`; PRIMARY_KEY, tabela `READ ONLY`. Atualizar estatísticas; remover a `_LOAD`; tabela concluída | `BDQ.<T>` |
| Orchestration | Running | `FINISH_RUN` | `FinishRun()` | Com todas as tabelas concluídas: copiar e conferir os ZIPs no backup, fechar a execução como `COMPLETE` e só então remover as tabelas de trabalho do `dk`, `extract/` e os ZIPs da entrada | `DI_LOAD_RUN` |

`<T>` é o `TABLE_NAME`. Os passos de uma tabela formam uma sequência única, na ordem da tabela: um passo só começa depois do anterior. Assim, o manifesto guarda sempre o passo corrente, e uma falha nunca é sobrescrita por outro passo da mesma tabela. As tabelas seguem em paralelo entre si. `SEAL_TABLE` vem depois de `RECONCILE_TABLE`: se a R4 falhar, a partição continua aberta para correção.

**Conversão de tipos** (`VALIDATE_STAGE`): números aceitam vírgula decimal, sem separador de milhar; datas aceitam `AAAA-MM-DD`, `DD/MM/AAAA` (com ou sem hora) e `AAAAMMDD`. Colunas do Oracle ausentes do layout entram como `NULL`, exceto `DATA_REFERENCIA`, que recebe a data do mês. As regras de validação estão no cabeçalho de `ValidateStage()`.

## 7. Erro e reexecução

**Registro de cada passo.** Todo passo de tabela roda dentro de `RunStep()`:

1. Antes: grava no manifesto da tabela `LOAD_STEP` = passo e `LOAD_STATUS` = `START`. Na primeira vez, cria o manifesto.
2. Executa o passo.
3. Sucesso: grava `COMPLETE` e as contagens devolvidas pelo passo, em uma única atualização.
4. Erro: grava `FAIL` e `ERROR_MESSAGE` e repassa o erro ao `targets`.

**Erro não para o processo.** O pipeline usa `tar_option_set(error = "trim")`: os passos em andamento terminam, os passos que dependem do que falhou não começam e as demais tabelas seguem. `FINISH_RUN` depende de todas as tabelas; com alguma em `FAIL`, ele não roda e a execução fica em aberto (`RUNNING`). Ao final, `_Main.R` lista as tabelas com `FAIL`, o passo e a mensagem.

**Reexecução.** Basta rodar `_Main.R` de novo. Com a execução em aberto, a data de referência é a mesma e o store do mês também. O `targets` pula os passos concluídos e começa cada tabela pelo passo que falhou. Exemplo: `HISTORICO_CLIENTE` falhou em `COPY_LOAD`; na reexecução, ela vai direto para `COPY_LOAD`.

**Passos que gravam fora do store podem ser repetidos.** Um erro pode ocorrer depois de uma gravação já confirmada:

| Passo | Como a repetição é segura |
| --- | --- |
| `EXTRACT_*`, `STAGE_TXT`, `CLEANSE_STAGE`, `CONFORM_TABLE` | sobrescrevem o arquivo ou a tabela de trabalho (`CREATE OR REPLACE`) |
| `VALIDATE_STAGE` | apaga a auditoria do manifesto antes de gravar |
| `COPY_LOAD` | recria a `_LOAD` vazia antes do `COPY` |
| `INSERT_TABLE` | DATA_REFERENCIA: partição do mês já com as linhas válidas é tratada como feita; com outra contagem, é erro. PRIMARY_KEY: só insere chaves ausentes; as existentes vêm do `COPY_LOAD`, contadas antes do `INSERT`, e um `INSERT` sem linhas com a `_LOAD` inteira já no destino é tratado como feito |
| `SEAL_TABLE` | renomeia a partição só se ainda não tiver o nome final; `READ ONLY` e estatísticas podem ser repetidos |

## 8. Modelo de controle

Quatro tabelas `DI_*` no Oracle (`BDQ`), com histórico completo.

```mermaid
erDiagram
  DI_LOAD_MAPPING ||--o{ DI_LOAD_MANIFEST : "TABLE_CODE"
  DI_LOAD_RUN ||--o{ DI_LOAD_MANIFEST : "1 por tabela"
  DI_LOAD_MANIFEST ||--o{ DI_LOAD_AUDIT : "0..n por linha"
```

| Tabela | Colunas |
| --- | --- |
| `DI_LOAD_MAPPING` | `TABLE_CODE` (PK), `TABLE_NAME`, `BATCH_NUM` (1 ou 2), `LOAD_MODE` (`DATA_REFERENCIA` ou `PRIMARY_KEY`), `LIFECYCLE_STAGE` (`QUALIFIED`) |
| `DI_LOAD_RUN` | `ID_DI_LOAD_RUN` (PK, UUIDv7), `JOB_NAME`, `DATA_REFERENCIA`, `RUN_STATE` (`RUNNING`, `COMPLETE`), `STARTED_AT`, `ENDED_AT`, `EXECUTED_BY`, `HOST_NAME` |
| `DI_LOAD_MANIFEST` | `ID_DI_LOAD_MANIFEST` (PK, UUIDv7), `ID_DI_LOAD_RUN`, `TABLE_CODE`, `LOAD_MODE`, `DATA_REFERENCIA`, `SOURCE_ZIP`, `SOURCE_FILE`, `FILE_SHA256` (índice), `FILE_SIZE_BYTES`, `FILE_ENCODING`, `TOTAL_ROW_COUNT`, `VALID_ROW_COUNT`, `REJECTED_ROW_COUNT`, `INSERTED_ROW_COUNT`, `EXISTING_ROW_COUNT`, `LOAD_STEP`, `LOAD_STATUS` (`START`, `COMPLETE`, `FAIL`), `ERROR_MESSAGE`, `CREATED_AT`, `UPDATED_AT`; único (`ID_DI_LOAD_RUN`, `TABLE_CODE`) |
| `DI_LOAD_AUDIT` | PK (`ID_DI_LOAD_MANIFEST`, `LINE_NUMBER`, `CONSTRAINT_NAME`), `CONSTRAINT_TYPE`, `SEVERITY` (`ERROR` rejeita a linha; `WARNING` só registra), `COLUMN_NAME`, `OBSERVED_VALUE`, `AUDITED_AT` |

**Regras**

- `DI_LOAD_MAPPING` lista as tabelas do processo. Incluir uma tabela é inserir uma linha, com a tabela já existente no Oracle e o TXT e o layout no ZIP do lote, localizados pelo `TABLE_CODE`.
- Tabela concluída: `LOAD_STEP` = `SEAL_TABLE` e `LOAD_STATUS` = `COMPLETE`.
- Reconciliação: R1 linhas lidas consecutivas, de 1 até a última, e arquivo não vazio (`STAGE_TXT`); R2 lidas = válidas + rejeitadas (`CONFORM_TABLE`); R3 válidas = inseridas + existentes, com existentes = 0 em DATA_REFERENCIA (`INSERT_TABLE`); R4 nenhuma linha da `_LOAD` falta na tabela final (`RECONCILE_TABLE`). Cada passo confere a sua regra e falha com a diferença; R2 e R3 também são CHECKs de `DI_LOAD_MANIFEST`.
- Toda tabela do processo tem PK. Tabelas no modo `DATA_REFERENCIA` têm a coluna `DATA_REFERENCIA` e partição mensal por intervalo.
- A auditoria guarda só a referência ao manifesto; tabela, arquivo e data vêm pela junção.
- PK duplicada: a primeira ocorrência (menor linha) entra; as seguintes são rejeitadas.
- Coluna a mais no TXT, em relação ao Oracle, é descartada, com `WARNING` em `DI_LOAD_AUDIT`.
- Restrições sintéticas: `FC_<TABELA>` (quantidade de campos), `NN_`, `DT_` e `ML_` seguidos de `<TABELA>_<COLUNA>` (NOT NULL, tipo, tamanho), `DR_<TABELA>` (`DATA_REFERENCIA` do arquivo diferente do mês) e `EX_<TABELA>_<COLUNA>` (coluna a mais, `WARNING`). CHECKs e PK usam o nome da constraint Oracle.
- Codificação do TXT: UTF-8 ou, com byte inválido, CP1252; a usada fica em `FILE_ENCODING`.

**Tipos da tabela conformada** (aceitos pelo `COPY` do oraduck)

| Oracle | DuckDB |
| --- | --- |
| `VARCHAR2`, `NVARCHAR2`, `CHAR`, `NCHAR` | `VARCHAR` |
| `NUMBER(p,s)` | `DECIMAL(p,s)`, com p até 38 |
| `NUMBER` sem precisão, `FLOAT` (só `FLOAT(126)`; precisão menor é erro) | `DECIMAL(38,0)` se for `NUMBER` com escala 0; nos demais, `DECIMAL(38,10)`, com mais de 10 casas decimais rejeitado |
| `BINARY_FLOAT`, `BINARY_DOUBLE` | `DOUBLE`; o `BINARY_FLOAT` passa antes pela precisão de 32 bits (`FLOAT`) |
| `DATE`, `TIMESTAMP` (sem fuso) | `TIMESTAMP`, aceito entre os anos 0001 e 9999 |

Outros tipos (`CLOB`, `BLOB`, `RAW`, `TIMESTAMP` com fuso) interrompem a tabela em `READ_CONSTRAINTS`. Nas tabelas `DI_*`, identificadores são `VARCHAR2(36 BYTE)`, instantes `TIMESTAMP WITH TIME ZONE`, todo `VARCHAR2` tem o tamanho em `BYTE` e os domínios fechados são garantidos por CHECK.

## 9. Templates SQL (`gpc.templates`)

Cada template faz uma ação, com cabeçalho roxy2 entre `/*` e `*/` (removido por `TemplateRead()`) e comentários sem acentos. `TemplateRender()` lê o template e troca as tags `{{tag_*}}`. As duas funções recebem o nome do arquivo sem a extensão `.template` (`"oracle_merge_DI_LOAD_MANIFEST.sql"`), que é acrescentada pela `TemplateRead()`. Template sem tags é lido pela `TemplateRead()`, porque a `TemplateRender()` exige tags nomeadas.

- **`duckdb_*`**: SQL do DuckDB, com o catálogo no nome das tabelas. Roda por `DuckdbExecute()` ou `DuckdbGetQuery()`.
- **`oracle_*`**: SQL nativo do Oracle, com um único comando sem `;` final ou um único bloco PL/SQL. Roda por `DuckdbOracleExecute()` (comandos) ou `DuckdbOracleQuery()` (consultas).

| Template | Passo | Faz |
| --- | --- | --- |
| `duckdb_select_DI_LOAD_MAPPING` | `_targets.R` | lê as tabelas com `LIFECYCLE_STAGE = 'QUALIFIED'` |
| `duckdb_select_DI_LOAD_RUN_LAST` | `_Main.R`, `START_RUN` | lê a última execução |
| `duckdb_select_DI_LOAD_RUN_STATUS` | `_Main.R` | lê a situação da execução e de cada tabela do mês |
| `duckdb_query_uuidv7` | `START_RUN`, todos | gera um UUIDv7 |
| `oracle_insert_DI_LOAD_RUN` | `START_RUN` | abre a execução (`RUNNING`) |
| `oracle_update_DI_LOAD_RUN` | `FINISH_RUN` | fecha a execução (`COMPLETE`) |
| `oracle_merge_DI_LOAD_MANIFEST` | todos | cria ou atualiza o manifesto no início do passo (`START`) |
| `oracle_update_DI_LOAD_MANIFEST` | todos | grava o estado final do passo e as contagens |
| `duckdb_select_DI_LOAD_MANIFEST_HASH` | `EXTRACT_TXT` | procura o hash do TXT em cargas concluídas de outros meses |
| `duckdb_query_layout_file` | `READ_LAYOUT` | lê o layout extraído |
| `duckdb_create_TABLE_STAGE` | `STAGE_TXT` | lê cada linha física do TXT e separa os campos em `VARCHAR` |
| `duckdb_select_TABLE_STAGE_COUNT` | `STAGE_TXT`, `CONFORM_TABLE` | conta o stage e devolve a última linha (R1, R2) |
| `duckdb_create_TABLE_CLEAN` | `CLEANSE_STAGE` | higieniza e padroniza em `VARCHAR` |
| `oracle_select_TABLE_COLUMNS` | `READ_CONSTRAINTS` | colunas, tipos, tamanhos e nulidade |
| `oracle_select_TABLE_CHECKS` | `READ_CONSTRAINTS` | CHECKs habilitados |
| `oracle_select_TABLE_PRIMARY_KEY` | `READ_CONSTRAINTS` | PK e suas colunas |
| `duckdb_create_TABLE_TYPED` | `VALIDATE_STAGE` | view com o texto de origem e o valor tipado de cada coluna |
| `duckdb_select_TABLE_AUDIT_RULE` | `VALIDATE_STAGE` | linhas que violam uma regra |
| `duckdb_select_TABLE_AUDIT_PRIMARY_KEY` | `VALIDATE_STAGE` | duplicatas de PK a partir da segunda ocorrência |
| `duckdb_create_table_audit` | `VALIDATE_STAGE` | grava `<T>_AUDIT` com todas as regras em uma consulta |
| `oracle_delete_DI_LOAD_AUDIT` | `VALIDATE_STAGE` | apaga a auditoria anterior do manifesto |
| `duckdb_insert_DI_LOAD_AUDIT` | `VALIDATE_STAGE` | copia `<T>_AUDIT` para `DI_LOAD_AUDIT` em um `INSERT` |
| `duckdb_select_TABLE_AUDIT_COUNT` | `VALIDATE_STAGE` | conta as linhas rejeitadas |
| `duckdb_create_TABLE_CONFORMED` | `CONFORM_TABLE` | grava `dk.main.<T>` com as linhas sem `ERROR` |
| `duckdb_select_TABLE_CONFORMED_COUNT` | `CONFORM_TABLE` | conta as linhas válidas |
| `oracle_create_TABLE_LOAD` | `COPY_LOAD` | bloco PL/SQL: recria a `_LOAD` vazia e sem índices |
| `duckdb_copy_TABLE_LOAD` | `COPY_LOAD` | `COPY … (FORMAT ORADUCK, CONNECTION 'ora_bulk')` |
| `oracle_select_TABLE_LOAD_COUNT` | `COPY_LOAD` | conta a `_LOAD` |
| `oracle_select_TABLE_LOAD_EXISTING` | `COPY_LOAD` | PRIMARY_KEY: conta as linhas da `_LOAD` cuja chave já está na tabela final |
| `oracle_select_TABLE_REFERENCE_COUNT` | `INSERT_TABLE` | DATA_REFERENCIA: conta as linhas do mês |
| `oracle_alter_TABLE_READ_WRITE` | `INSERT_TABLE` | PRIMARY_KEY: bloco PL/SQL que abre a tabela se estiver fechada |
| `oracle_insert_TABLE_DATA_REFERENCIA` | `INSERT_TABLE` | `INSERT /*+ APPEND ENABLE_PARALLEL_DML PARALLEL(<T>, 8) */` da `_LOAD` |
| `oracle_insert_TABLE_PRIMARY_KEY` | `INSERT_TABLE` | `INSERT /*+ APPEND ENABLE_PARALLEL_DML PARALLEL(<T>, 8) */ … WHERE NOT EXISTS` pela PK |
| `oracle_select_TABLE_LOAD_MISSING` | `INSERT_TABLE`, `RECONCILE_TABLE` | R4: linhas da `_LOAD` ausentes na tabela final; no `INSERT_TABLE`, confere um `INSERT` sem linhas |
| `oracle_alter_partition_read_only` | `SEAL_TABLE` | bloco PL/SQL: renomeia a partição do mês se preciso e a fecha |
| `oracle_alter_TABLE_READ_ONLY` | `SEAL_TABLE` | PRIMARY_KEY: bloco PL/SQL que fecha a tabela se estiver aberta |
| `oracle_gather_table_stats` | `SEAL_TABLE` | bloco PL/SQL de estatísticas da partição ou da tabela |
| `oracle_drop_TABLE_LOAD` | `SEAL_TABLE` | bloco PL/SQL: remove a `_LOAD` se existir |
| `duckdb_drop_TABLE_WORK` | `FINISH_RUN` | remove `_STAGE`, `_CLEAN`, `_AUDIT` e `_TYPED` do `dk` |

As tags de cada template estão no seu cabeçalho. A instalação das tabelas `DI_*` fica em `Sources/oracle_create_DI_LOAD_TABLES.sql`, executado uma vez pelo responsável do banco.

A partição do mês se chama `P_<TABELA>_DATA_REFERENCIA_YYYYMMDD` (com o dia 01); a data entra como `DATE 'YYYY-MM-01'`.

## 10. Funções R

Uma função por arquivo, cabeçalho roxygen2 completo, sem `for`, sem função nomeada dentro de função. As funções de passo estão na seção 6.

**`gpc.gerais/Funcoes`: existentes** (testadas no servidor; o ingestion só as chama)

| Função | Faz | Devolve |
| --- | --- | --- |
| `DuckdbConnection()` | Conexão ativa com o DuckDB e os catálogos `im`, `dk`, `ora` e `ora_bulk` | conexão |
| `DuckdbExecute(querySQL)` | `DBI::dbExecute(DuckdbConnection(), querySQL)` | nada |
| `DuckdbGetQuery(querySQL)` | `DBI::dbGetQuery(DuckdbConnection(), querySQL)` | data frame |
| `TemplateRead()` | Lê um template | texto |
| `TemplateRender()` | Lê o template pela `TemplateRead()` e troca as tags `{{tag_*}}` | SQL pronto |

**`gpc.gerais/Funcoes`: novas**

| Função | Faz | Devolve |
| --- | --- | --- |
| `DuckdbOracleExecute(querySQL)` | Comando ou bloco PL/SQL no Oracle por `oracle_execute('ora', …)`, com as aspas simples dobradas | linhas afetadas |
| `DuckdbOracleQuery(querySQL)` | Consulta nativa no Oracle por `oracle_query('ora', …)`, com as aspas simples dobradas | data frame |
| `FileSha256()` | SHA-256 de um arquivo | texto de 64 caracteres |
| `LogNodeRun()` | Envolve cada passo (via `tar_hook_outer()`) com a telemetria; no `on.exit()`, chama `log_stop()` | resultado do passo |

**`gpc.ingestion/Funcoes`: orquestração**

| Função | Faz | Devolve |
| --- | --- | --- |
| `FindReferenceDate()` | Decide o mês pela regra da seção 5 e confere os dois ZIPs | data `YYYY-MM-01` |
| `RunStep()` | Registra início, fim ou erro de um passo no manifesto (seção 7) | resultado do passo |
| `GetPaths()` | Caminhos de entrada, backup e store, em um único lugar | lista |
| `NameZipFile()` | Nome do ZIP do lote no mês (`bdqvNN_YYYYMM01.zip`) | texto |
| `ExtractZipEntry()` | Extrai do ZIP o único arquivo compatível com um padrão | caminho |

## 11. Pipeline `targets` e telemetria

`_Main.R`:

1. `FindReferenceDate()`.
2. Aponta o store para `/soft/bdq/data/ufrgs/gpc.ingestion/YYYYMM` e passa a data ao pipeline.
3. `targets::tar_make()`.
4. Lista as tabelas com `FAIL` (passo e mensagem) ou informa a execução `COMPLETE`.

`_targets.R`:

- `tar_option_set(error = "trim")`.
- Lê `DI_LOAD_MAPPING` e monta um `tar_map()` com os passos de cada tabela, em ordem.
- O ZIP do lote de cada tabela é um alvo `format = "file"` (`input_zip`) do qual a extração depende, e os passos depois do `STAGE_TXT` dependem também do `extract_txt`: trocar o ZIP ou o TXT refaz toda a cadeia da tabela, já que as tabelas de trabalho ficam fora do controle do `targets`.
- Cada passo de tabela é `RunStep(<LOAD_STEP>, …, <função do passo>)`; o argumento `afterStep` mantém a sequência quando o passo não recebe dados do anterior.
- `EXTRACT_TXT` e `EXTRACT_LAYOUT` usam `format = "file"`: se o arquivo extraído sumir, o passo é refeito.
- `FINISH_RUN` usa `tar_combine()` sobre todos os `SEAL_TABLE`.
- `tar_map()`, `tar_combine()` e `tar_hook_outer()` são do pacote `tarchetypes`.

```mermaid
flowchart LR
  R[start_run] --> X1[extract_txt] --> X2[extract_layout] --> X3[read_layout] --> X4[stage_txt]
  X4 --> V1[cleanse_stage] --> V2[read_constraints] --> V3[validate_stage] --> V4[conform_table]
  V4 --> C1[copy_load] --> C2[insert_table] --> C3[reconcile_table] --> C4[seal_table]
  C4 --> F[finish_run]
```

Os passos entre `start_run` e `finish_run` se repetem por tabela. 

**Telemetria:** o `tar_hook_outer()` envolve cada passo em `LogNodeRun()`. Um arquivo por passo em `<store>/telemetry/<passo>_<AAAAMMDD_HHMMSS>.log`, com intervalo de 1 segundo e o nome do passo em cada linha. O `on.exit()` grava mesmo se o passo falhar. Sem o pacote `autometric`, a execução para com erro. Passo com menos de 1 segundo não gera linhas.

## 12. Comportamento das extensões Oracle

Confirmado no código-fonte da [extensão oracle](https://github.com/cofin/duckdb-oracle) e do [oraduck](https://github.com/hugues31/oraduck).

**Extensão `oracle` (`ora`)**

- `oracle_execute('ora', '<comando>')` roda um comando ou um bloco PL/SQL no Oracle. Recusa `SELECT`. Faz commit a cada chamada.
- `oracle_query('ora', '<consulta>')` roda um `SELECT` nativo e devolve o resultado ao DuckDB.
- O comando vai como texto entre aspas simples: as aspas simples de dentro são dobradas.
- Pelo catálogo, `SELECT` e `INSERT` em `ora.BDQ.*` funcionam; `UPDATE` e `DELETE` não. Por isso as atualizações do manifesto e da execução usam `oracle_execute`.
- `INSERT` pelo catálogo é atômico por comando e não roda dentro de transação explícita do DuckDB.
- `INSERT` pelo catálogo envia `NULL` às colunas omitidas: o `DEFAULT` da coluna no Oracle não é aplicado, e colunas `NOT NULL` com padrão (como `AUDITED_AT`) são informadas no comando.
- O processo precisa de `NLS_LANG` com `AL32UTF8` (por exemplo, `AMERICAN_AMERICA.AL32UTF8`). Sem ela, a extensão grava os caracteres não ASCII como caracteres de substituição (U+FFFD). O `oraduck` não depende dessa variável.

**`oraduck` (`ora_bulk`)**

- `COPY (SELECT …) TO '<SCHEMA>.<TABELA>' (FORMAT ORADUCK, CONNECTION 'ora_bulk')` carrega em direct path. O número de sessões Oracle segue o `threads` do DuckDB.
- A tabela de destino precisa existir e não pode ter índice; por isso a `_LOAD` não tem índice.
- Uma linha inválida derruba o `COPY` inteiro e nada fica visível antes do fim. A validação no DuckDB vem antes.
- Texto vazio vira `NULL`. Tipos aceitos: inteiros, `DECIMAL`, `DOUBLE`, `VARCHAR`, `DATE` e `TIMESTAMP`. `UUID` e `TIMESTAMPTZ` precisam de `CAST`.

**`quack` (`im` e `dk`)**

- O comando entre tabelas do `dk` é enviado ao servidor quack. Expressões que o quack não envia, como `NULLIF()` e `if()`, fazem o `CREATE TABLE AS` falhar ("Multiple streaming scans or streaming scans + CTAS / insert"). Nesses casos usa-se `CASE`.
