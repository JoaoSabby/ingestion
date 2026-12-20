# gpc.ingestion

<p align="center">
  <img src="diagramas/replay_dados_registro.svg" alt="Replay animado do fluxo dos dados: o token sai do ZIP, vira TXT, linhas, tabela tipada, linhas válidas, _STAGE e tabela oficial e muda do laranja ao turquesa; tokens menores descem às tabelas de registro na função que grava cada uma." width="100%">
</p>

Importação mensal das tabelas que chegam nos ZIPs do mês (`bdqv01` e `bdqv02`) para as tabelas oficiais do Oracle. O R orquestra, o `targets` executa um pipeline por tabela e mês, o DuckDB lê, tipa e valida o TXT, e o Oracle recebe os dados por uma tabela `_STAGE`, com auditoria das linhas rejeitadas, selo da partição, estatísticas, perfil e manifesto.

O replay acima mostra o caminho de uma tabela em um mês: cada parada é uma função do pipeline, o token muda de forma quando o dado se transforma e vai do laranja (ZIP) ao turquesa (concluído). Na faixa do meio ficam as tabelas de registro: cada uma recebe um token na função que a grava (`DI_INGEST_RUN` antes do pipeline, `DI_INGEST_MANIFEST` a cada fase, `DI_EXCEPTION_STAGE`, `DI_INGEST_AUDIT`, `DQ_PROFILE_TABLE` e `DQ_PROFILE_COLUMN`); a `ERR$_<TABELA>` só recebe linha quando a carga falha. A versão em página está em [`diagramas/replay_dados_registro.html`](diagramas/replay_dados_registro.html).

## Sumário

- [Estrutura](#estrutura)
- [Antes da primeira execução](#antes-da-primeira-execução)
- [Execução](#execução)
- [Do _Main.R à IngestCurrent](#do-_mainr-à-ingestcurrent)
- [RunPipeline: uma tabela em um mês](#runpipeline-uma-tabela-em-um-mês)
- [O pipeline](#o-pipeline)
- [Fluxo dos dados](#fluxo-dos-dados)
- [Mapa das funções](#mapa-das-funções)
- [Modelo das tabelas DI_* e DQ_*](#modelo-das-tabelas-di_-e-dq_)
- [Configuração](#configuração)
- [Teste integrado em contêiner](#teste-integrado-em-contêiner)

## Estrutura

```text
gpc.ingestion/
├── _Main.R            # ponto de entrada: source(_Setup.R) e IngestCurrent()
├── _Setup.R           # pacotes (p_load), conflitos de nomes e tar_source das funções
├── _targets.R         # opções do targets e do crew; chama BuildPipeline()
├── config.yaml        # pastas, nomes dos arquivos e parâmetros, lidos pela ConfigPipeline()
├── Funcoes/           # funções do ingestion: orquestração, BuildPipeline* e nós
├── gpc.gerais/        # funções gerais (Config*, Duckdb*, Db, logger), destino gpc.gerais
├── gpc.templates/     # templates SQL do DuckDB e do Oracle, destino R_DIR_TEMPLATE
├── Sources/           # DDL das tabelas DI_* e DQ_*, contratos JSON e Ingestion Report
├── diagramas/         # diagramas deste README (HTML e PNG) e o replay animado (SVG)
├── docker/            # ambiente de teste integrado
├── quack_server/      # inicialização do servidor Quack (catálogos im e dk)
└── valkey_server/     # inicialização do Valkey (armazenamento chave-valor)
```

## Antes da primeira execução

1. Criar as tabelas de controle no schema da conexão com os scripts `Sources/oracle_create_*.sql` (ou o `Sources/create_tables_ingestion.sql.template`, que apaga e recria todas): `DI_INGEST_MAPPING`, `DI_INGEST_RUN`, `DI_INGEST_MANIFEST`, `DI_INGEST_AUDIT`, `DQ_PROFILE_TABLE`, `DQ_PROFILE_COLUMN` (com as views `VW_DQ_PROFILE_COLUMN_*`) e `DI_EXCEPTION_STAGE`.
2. Criar a tabela de erros `ERR$_<TABELA>` de cada tabela oficial com `Sources/oracle_create_ERR_TABLE.sql` (`DBMS_ERRLOG`).
3. Cadastrar as tabelas na `DI_INGEST_MAPPING`: `TABLE_CODE`, `TABLE_NAME`, `BATCH_NUM` (1 = `bdqv01`, 2 = `bdqv02`), `LIFECYCLE_STAGE` e `LOAD_MODE` (`APPEND` ou `MERGE`). Só as `QUALIFIED` entram na carga.
4. Disponibilizar os templates de `gpc.templates/` na pasta de `R_DIR_TEMPLATE` e escolher o armazenamento das funções `Config*` em `R_DB_KEY_VALUE` (`duckdb` ou `valkey`).

## Execução

A partir da pasta do projeto:

```bash
Rscript _Main.R
```

O `_Main.R` carrega o `_Setup.R`, liga o `global_entrace()` e chama a `IngestCurrent()`. A `IngestBackup()` está comentada: a carga a partir do backup é implementação futura.

## Do _Main.R à IngestCurrent

![Os sete passos da IngestCurrent](diagramas/passos_macro.png)

[Abrir em página](diagramas/passos_macro.html)

1. **Trava e configura.** `CreateIngestionLock()` cria a pasta-trava `<path_store>/pipeline.lock` com o dono do processo (uma trava de processo morto é removida, e a própria `IngestCurrent` apaga a sua no `on.exit`). `ConfigReset()` zera o armazenamento chave-valor e `ConfigPipeline()` grava o `config.yaml` conferido.
2. **Encontra os ZIPs.** `GenerateZipFilesTable()` lista os ZIPs de `path_input` pelo `zip_name_regex`. Sem ZIP, a `IngestCurrent` devolve `FALSE`.
3. **Define o mês.** `DefineIngestCurrent()` toma o mês mais antigo da entrada e interrompe se ele não for o seguinte ao último mês do manifesto.
4. **Escolhe as tabelas.** `ComposeIngestionTableList()` junta as tabelas `QUALIFIED` da `DI_INGEST_MAPPING` aos ZIPs do mês pelo `BATCH_NUM`. A `IngestCurrent` retira as que já estão `CONCLUDED` ou `REGISTERED` no manifesto e acrescenta `STORE_PIPELINE = <path_store>/<AAAAMMDD>/<TABELA>`. Se todas já foram concluídas e ainda há ZIP na entrada, ela interrompe.
5. **Registra a execução.** Gera um UUIDv7 no DuckDB, grava `ingest_process` e `ingest_run_id` e registra a execução com `Publish_DI_INGEST_RUN()` (`CURRENT`, `NEW_MONTH`). Os manifestos apontam para essa execução.
6. **Roda o pipeline por tabela.** `RunPipeline()` é chamada uma vez por tabela, em sequência, e os resultados são empilhados em `ingestionResults` com o `ID_DI_INGEST_RUN`.
7. **Arquiva os ZIPs.** Só sem `FAIL`: `ArchiveCurrentSourceZips()` copia os ZIPs para `path_backup/<AAAAMMDD>`, confere o tamanho e os apaga da entrada. Com alguma tabela em `FAIL`, a `IngestCurrent` interrompe e os ZIPs ficam na entrada. Depois de corrigir a causa, basta rodar o mesmo comando: as tabelas já concluídas são puladas.

## RunPipeline: uma tabela em um mês

1. `tar_destroy()` apaga o store da tabela no mês: toda execução da unidade recomeça do zero.
2. `ConfigSet()` grava `pipeline_concluded = FALSE`, `pipeline_skipped_steps = ""` e `pipeline_ingestion_table` (a linha da tabela), lidas pelos nós nos workers.
3. `tar_make()` roda o `_targets.R` no store da tabela, com o reporter `balanced`, o `crew` e o log em `logger/tar_make.log`. Um erro de nó vira a mensagem de falha da tabela.
4. `ReadIngestionResult()` devolve `COMPLETE` quando o manifesto termina em `CONCLUDED` ou `REGISTERED` sem erro, ou quando o arquivo é igual ao último entregue (`MERGE`). Senão, `FAIL` com a mensagem.

## O pipeline

O `_targets.R` carrega o `_Setup.R` e define as opções: todos os pacotes carregados nos workers, resultados em `parquet` com `zstd` nível 7, `error = "stop"` com workspace, memória transitória, leitura e gravação pelos próprios workers e um `crew_controller_local` com `ingestion_workers` workers e um de reserva. Ele termina chamando a `BuildPipeline()`.

A `BuildPipeline()` junta as sete fases, cada uma com o seu `BuildPipeline<Fase>()` (um `tar_plan()` de nós `nome = Funcao(arg = target)`, sem lógica), e envolve cada nó com dois hooks:

- `HookBeforeOperation()`: antes de cada nó, no worker, resolve os conflitos de nomes, limpa o cache do catálogo Quack (`DuckdbClearCache()`) e configura o logger.
- `HookOuterOperation()`: com `pipeline_concluded`, o nó devolve `tibble(PIPELINE_CONCLUDED = TRUE)` sem rodar; nó listado em `pipeline_skipped_steps` devolve `tibble(PIPELINE_SKIPPED = TRUE)`; os demais rodam dentro de `LoggerPipelineError()` e `LoggerPipelineTelemetry()`.

Todo nó devolve um tibble com as chaves `TABLE_CODE` e `DATA_REFERENCIA` mais as colunas que a sua função acrescenta.

| Fase | Nós (alvo = função) | O que faz |
| --- | --- | --- |
| 01 Setup | `pipelinePlan = PublishMonitorPlan`, `sourceZip = CheckSourceZip`, `targetTable = CheckTableOracle`, `loadedPartition = CheckLoadedPartitionOracle`, `workSchema = CreateWorkSchema`, `ingestManifest = CreateManifest` | Plano do monitor do pipeline, conferência do ZIP e da tabela de destino, detecção do mês já carregado, schema de trabalho `dk.INGESTION` com a macro `VARCHAR_HANDLING` e manifesto em `STARTED`. |
| 02 Acquisition | `sourceZipHash = CheckSourceZipHash`, `sourceDataFile = ExtractSourceDataFile`, `sourceLayoutFile = ExtractSourceLayoutFile`, `sourceLayout = LoadSourceLayout` | SHA-256 do ZIP, extração do TXT e do layout para `<store>/extracted_txt` (manifesto em `EXTRACTED`) e leitura validada do layout. |
| 03 Contract | `tableStructure = ReadTableStructureOracle`, `columnMapping = ComposeColumnMapping`, `uniqueKey = ComposeUniqueKey` | Colunas, `CHECK` e annotations da tabela oficial, mapeamento campo a campo do layout para o Oracle e chave única da carga. |
| 04 Staging | `sourceData = LoadSourceData`, `dataType = CastDataType` | Leitura do TXT no DuckDB (`<TABELA>_SOURCE`, com o número da linha física) e conversão para os tipos da carga, com o tratamento do texto (`<TABELA>_TYPE`). |
| 05 Validation | `dataFinding = DetectDataFinding`, `sourceDate = CheckSourceDate`, `dataCount = CheckDataCount`, `dataBatch = ValidateTableBatch` | Apontamentos por linha (`FIELD_COUNT`, `CONVERSION`, `ENCODING`, mês diferente da carga, chave repetida) em `<TABELA>_FINDING` e a reconciliação R1 das contagens. O nó `enrichedTable = EnrichTable` está comentado. |
| 06 Publication | `stageTable = CopyTableStageOracle`, `stageExceptions = ValidateTableStageOracle`, `auditTable = PublishAudit`, `insertedTable = InsertTableOracle`, `reconciledTable = ReconcileTableOracle`, `sealedTable = SealTableOracle`, `tableStats = GatherTableStatsOracle`, `profileColumn = PublishProfile` | `_STAGE` no Oracle, constraints com `EXCEPTIONS INTO`, auditoria, carga na tabela oficial, reconciliação R3, selo da partição, estatísticas e perfil. |
| 07 Teardown | `concludedManifest = PublishManifest`, `workTables = DropWorkTables`, `ingestionReport = RenderIngestionReport` | Manifesto em `CONCLUDED` (ou `REGISTERED`), limpeza do TXT, do schema de trabalho, da `_STAGE` e das chaves `pipeline_`, e o Ingestion Report em `<store>/report/ingestion_report.html`. |

### Tratamento do texto

Só nas colunas `VARCHAR2` e `CHAR` da tabela oficial, pela macro `VARCHAR_HANDLING`: `NA`, `''` e `""` viram nulo; o caractere de substituição `U+FFFD` vira espaço; `¹²³` viram `123`; o texto fica sem acento e em maiúsculas; qualquer caractere fora da lista permitida vira espaço; e os espaços repetidos e das pontas são retirados. As colunas marcadas com a annotation `HASH` não são tratadas.

### Carga no Oracle

1. `CopyTableStageOracle()` recria a `<TABELA>_STAGE` por CTAS (`NOLOGGING`, `ROW STORE COMPRESS ADVANCED`, `PARALLEL`, sem índices), com as constraints de nulidade, tamanho, precisão e `CHECK` criadas `DISABLE`, e copia do DuckDB as linhas sem apontamento (`COPY ... FORMAT ORADUCK`).
2. `ValidateTableStageOracle()` habilita as constraints com `ENABLE VALIDATE ... EXCEPTIONS INTO DI_EXCEPTION_STAGE` e liga cada `ROWID` violado ao número da linha do TXT.
3. `PublishAudit()` grava na `DI_INGEST_AUDIT` uma linha por linha com apontamento: o registro bruto e os apontamentos em JSON validado pelo contrato `Sources/contract_DI_INGEST_AUDIT_AUDIT_CONTENT.json`.
4. `InsertTableOracle()` roda um bloco PL/SQL em uma transação: manifesto em `VALIDATED`; interrupção se as rejeitadas passam de `max_rejected_pct` do total; no `APPEND`, interrupção se o mês já tem linhas; abertura da partição se estiver `READ ONLY`; `INSERT /*+ APPEND PARALLEL */` (`APPEND`) ou `MERGE` que só atualiza o que mudou (`MERGE`), sem as linhas da `DI_EXCEPTION_STAGE` e com `LOG ERRORS INTO ERR$_<TABELA>`; qualquer linha na `ERR$` desfaz a carga; manifesto em `LOADED`. Em erro, desfaz tudo e devolve o selo à partição.
5. `ReconcileTableOracle()` faz a R3: no `APPEND`, carregadas = válidas; no `MERGE`, carregadas ≤ válidas; e as linhas da partição do mês batem com as carregadas.
6. `SealTableOracle()` renomeia a partição para `P_<TABELA>_DATA_REFERENCIA_AAAAMMDD` (ou `P_ALL`) e a deixa `READ ONLY`.
7. `GatherTableStatsOracle()` coleta as estatísticas incrementais, com histograma de frequência nas colunas `ENUM` e `BINARY`. `PublishProfile()`, só no `APPEND`, grava `DQ_PROFILE_TABLE` e `DQ_PROFILE_COLUMN`.

Nenhuma linha é apagada da tabela oficial: um registro ausente do TXT permanece.

### Fases do manifesto e casos especiais

O manifesto (`DI_INGEST_MANIFEST`, um registro por tabela e mês) passa por `STARTED`, `EXTRACTED`, `VALIDATED`, `LOADED` e `CONCLUDED`.

- **Mês já carregado (`APPEND`).** Se a partição do mês já tem linhas e o manifesto está `LOADED` com a mesma contagem, a `CheckLoadedPartitionOracle()` lista os nós de carga em `pipeline_skipped_steps` (do `sourceZipHash` ao `reconciledTable`), e o manifesto termina em `REGISTERED`: só selo, estatísticas, perfil e manifesto são refeitos. Linhas no mês sem esse manifesto interrompem a carga: a decisão é humana, porque não há `DELETE` na tabela oficial.
- **Mesmo arquivo (`MERGE`).** Se o TXT tem o mesmo `FILE_SHA256` da última entrega concluída, a `ExtractSourceDataFile()` conclui o manifesto com as contagens copiadas, apaga o que extraiu e grava `pipeline_concluded`: os nós seguintes não rodam.
- **ZIP repetido (`APPEND`).** Um ZIP com o mesmo `ZIP_SHA256` de outro mês interrompe na `CheckSourceZipHash()`.
- **Reconciliação R1.** A `CheckDataCount()` interrompe se a última linha lida passa das linhas do TXT, se o arquivo está vazio ou se as linhas lidas diferem do total do layout.

## Fluxo dos dados

![Fluxo dos dados do ZIP à tabela oficial no Oracle](diagramas/fluxo_dados.png)

[Abrir em página](diagramas/fluxo_dados.html)

As colunas são as fases do `BuildPipeline` e as raias, o sistema em que cada função trabalha: arquivos, motor DuckDB (`dk.INGESTION`), dados no Oracle e controle no Oracle. As setas seguem o caminho do dado: o TXT extraído vira `<TABELA>_SOURCE`, `<TABELA>_TYPE` e `<TABELA>_FINDING` no DuckDB; as linhas válidas vão para a `_STAGE`; as rejeitadas, para a auditoria; e a `_STAGE` alimenta a tabela oficial, que é reconciliada, selada e perfilada.

## Mapa das funções

O mapa está em dois níveis de zoom. A visão geral mostra todas as funções chamadas desde o `_Main.R`: a orquestração, as sete fases em colunas, com os nós empilhados na ordem do `BuildPipeline`, e as funções de apoio. Os zooms detalham cada função com a chamada, as entradas, o retorno e o que ela toca.

Escolhemos colunas por fase com as entradas coloridas pela fase de origem, em vez de um grafo de setas: com 30 nós e cerca de 40 dependências, as setas virariam um emaranhado, enquanto a cor da etiqueta mostra de onde vem cada entrada sem cruzar nada. As setas ficam para o caminho dos dados, no diagrama de fluxo acima.

![Mapa das funções: visão geral](diagramas/funcoes_visao_geral.png)

[Abrir em página](diagramas/funcoes_visao_geral.html)

| Zoom | Conteúdo |
| --- | --- |
| [Orquestração](diagramas/funcoes_orquestracao.png) ([página](diagramas/funcoes_orquestracao.html)) | `_Main.R`, `IngestCurrent()`, `RunPipeline()`, `_targets.R`, `BuildPipeline()` e hooks |
| [01 Setup e 02 Acquisition](diagramas/funcoes_fases_setup_acquisition.png) ([página](diagramas/funcoes_fases_setup_acquisition.html)) | conferências, manifesto e extração |
| [03 Contract, 04 Staging e 05 Validation](diagramas/funcoes_fases_contract_validation.png) ([página](diagramas/funcoes_fases_contract_validation.html)) | contrato, leitura, tipagem e apontamentos |
| [06 Publication e 07 Teardown](diagramas/funcoes_fases_publication_teardown.png) ([página](diagramas/funcoes_fases_publication_teardown.html)) | carga no Oracle, selo, perfil, manifesto e limpeza |

Nos zooms, a marca **PULA SE CARREGADO** indica os nós dispensados quando o mês já está carregado.

## Modelo das tabelas DI_* e DQ_*

![Modelo das tabelas DI_* e DQ_*](diagramas/modelo_er.png)

[Abrir em página](diagramas/modelo_er.html)

- `DI_INGEST_MAPPING`: cadastro das tabelas (código, nome, grupo do ZIP, ciclo de vida e modo de carga).
- `DI_INGEST_RUN`: uma linha por execução, com UUIDv7, origem e motivo.
- `DI_INGEST_MANIFEST`: um registro por tabela e mês, com a origem, os hashes, a fase e as contagens; o índice por `TABLE_NAME`, `FILE_SHA256` e `INGEST_PHASE` localiza a entrega repetida.
- `DI_INGEST_AUDIT`: uma linha por linha do TXT com apontamento, em JSON.
- `DQ_PROFILE_TABLE` e `DQ_PROFILE_COLUMN`: perfil da partição carregada; a de colunas é particionada por mês e guarda o perfil de cada tipo em JSON (`Sources/contract_DQ_PROFILE_COLUMN_PROFILE_CONTENT.json`).
- `DI_EXCEPTION_STAGE` e `ERR$_<TABELA>`: tabelas de trabalho da validação na `_STAGE` e da carga, sem FK.

## Configuração

O `config.yaml` é lido pela `ConfigPipeline()` e gravado nas funções `Config*`.

| Chave | Uso |
| --- | --- |
| `path_input`, `path_backup`, `path_store` | entrada dos ZIPs, backup por mês e store do `targets` |
| `zip_name_regex` | nome do ZIP: grupo 1 = número do ZIP (`BATCH_NUM`), grupo 2 = data de referência `AAAAMM01` |
| `data_file_name`, `layout_file_name` | nomes do TXT e do layout dentro do ZIP |
| `ingestion_workers` | workers do `crew` que rodam em paralelo os nós de uma tabela |
| `max_rejected_pct` | percentual máximo de linhas rejeitadas; vazio desliga a regra |
| `read_max_line_size`, `read_buffer_size` | linha máxima e buffer da leitura do TXT |
| `enum_max_distinct` | limite de distintos para a coluna ser `ENUM` no perfil (até 2048) |
| `report_palette` | cores dos gráficos do Ingestion Report |
| demais chaves | plano e serviços do monitor do pipeline |

## Teste integrado em contêiner

O `docker/compose.yaml` sobe um Oracle de teste, o Valkey e um contêiner com R 4.6.1, DuckDB 2.0.1, as extensões, o Instant Client 19.32 e os servidores Quack dos catálogos `im` e `dk`. A partir da pasta `docker/`:

```bash
docker compose up -d --build
docker compose exec ludu Rscript docker/teste/preparar_teste.R
docker compose exec ludu Rscript _Main.R
```

Para testar no Oracle Database 19c Enterprise Edition, com a imagem oficial do Oracle Container Registry (exige `docker login container-registry.oracle.com`, aceitar os termos do repositório `database/enterprise_ru` e uma Release Update 19.28 ou posterior, por causa das `ANNOTATIONS`), acrescenta-se `-f compose.yaml -f compose.oracle19.yaml` a cada comando `docker compose`.

O primeiro `_Main.R` carrega setembro de 2026; o segundo, outubro. O `preparar_teste.R` recomeça o teste do zero: recria as tabelas no Oracle, esvazia a entrada, o backup e os stores e grava os ZIPs. As funções de `docker/gerais/` substituem as de `gpc.gerais` só nesse ambiente.

## Sobre os diagramas

Os diagramas foram feitos com a skill diagram-design, no tema padrão. Cada um tem a versão em página (`.html`) e a imagem (`.png`) em `diagramas/`. O replay é um SVG animado sem JavaScript, por isso roda direto na página do repositório.
