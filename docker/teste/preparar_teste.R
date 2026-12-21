#' @title Preparação do teste integrado
#'
#' @description
#' Recomeça o teste integrado do zero: recria no Oracle de teste as tabelas de controle
#' e as tabelas de dados, limpa as pastas do processamento e grava os ZIPs de dois
#' meses consecutivos (`202609` e `202610`).
#'
#' @details
#' Executado dentro do contêiner `ludu` do `docker/compose.yaml`, a partir da pasta do
#' projeto:
#'
#' ```bash
#' docker compose exec ludu Rscript docker/teste/preparar_teste.R
#' ```
#'
#' 1. Remove as tabelas do schema `BDQ` deixadas por uma execução anterior.
#' 1. Executa, comando a comando, os scripts de DDL de `Sources/` e o
#'     `docker/teste/oracle_create_TST_TABLES.sql`, como estão.
#' 1. Cria as procedures de perfil da sessão (`oracle_create_procedure_CONFIG_SESSION_OLAP_*.sql.template`).
#' 1. Esvazia as pastas de entrada, de backup e dos stores do `targets`.
#' 1. Grava os ZIPs de cada mês, no padrão da entrada (`bdqv01_AAAAMM01.zip` e
#'     `bdqv02_AAAAMM01.zip`), com o TXT (`<tabela>_AAAAMM01.txt`) em UTF-8 (`;` como
#'     separador, sem cabeçalho) e o layout (`<tabela>_AAAAMM01_layout.txt`) no formato da
#'     extração, em Latin-1, montado por `ComposeTestLayout()` com as definições de
#'     `docker/teste/dados_teste.R`.
#'
#' | ZIP | Tabela | Casos cobertos |
#' | --- | --- | --- |
#' | `bdqv01` | `tstv01` (`TST_CONTA`) | data fora do FORMATO do layout, número inválido, linha curta, CHECK de domínio; em `202610`, coluna nova no layout, que reprova a carga |
#' | `bdqv01` | `tstv03` (`TST_BORDA`) | escala acima de 10, `DATAHORA` com fração acima de seis dígitos, mês 13, texto acima do limite |
#' | `bdqv02` | `tstv02` (`TST_CANAL`) | acentos e chaves já existentes no Oracle |
#' | `bdqv02` | `tstv04` (`TST_MOVIMENTO`) | mil linhas ou mais por mês, vírgula decimal, mês errado, CHECK, escala acima da declarada, `DATAHORA` impossível |
#'
#' Todos os dados são fictícios.
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Funcoes de conexao do ambiente de teste e de execucao no Oracle, com os pacotes que usam
pacman::p_load(
  char = c(
    "cli", "rlang", "stringr", "purrr", "zip", "DBI", "duckdb", "tibble", "dplyr", "bit64",
    "targets"
  ),
  install = FALSE
)
walk(
  .x = c(
    file.path(
      Sys.getenv("R_DIR_GERAIS"),
      c("DuckdbConnection.R", "DuckdbGetQuery.R", "TemplateRead.R", "TemplateRender.R")
    ),
    "gpc.gerais/Funcoes/DuckdbGetQueryTemplate.R",
    "gpc.gerais/Funcoes/DuckdbOracleExecute.R",
    "gpc.gerais/Funcoes/DuckdbOracleQuery.R",
    "gpc.gerais/Funcoes/LoggerPipelineQuery.R",
    "docker/teste/WriteTestZip.R",
    "docker/teste/ComposeTestLayout.R"
  ),
  .f = source
)

# Remove as tabelas do BDQ deixadas por uma execucao anterior
DuckdbOracleExecute(paste(
  "BEGIN",
  "  FOR v_data_table IN (SELECT TABLE_NAME FROM USER_TABLES) LOOP",
  "    EXECUTE IMMEDIATE 'ALTER TABLE ' || v_data_table.TABLE_NAME || ' READ WRITE';",
  "    EXECUTE IMMEDIATE 'DROP TABLE ' || v_data_table.TABLE_NAME || ' CASCADE CONSTRAINTS PURGE';",
  "  END LOOP;",
  "END;",
  sep = "\n"
))

# Scripts de DDL na ordem das dependencias entre as tabelas
ddlScripts <- c(
  "Sources/oracle_create_DI_INGEST_RUN.sql",
  "Sources/oracle_create_DI_INGEST_MAPPING.sql",
  "Sources/oracle_create_DI_INGEST_MANIFEST.sql",
  "Sources/oracle_create_DI_INGEST_AUDIT.sql",
  "Sources/oracle_create_DQ_PROFILE_TABLE.sql",
  "Sources/oracle_create_DQ_PROFILE_COLUMN.sql",
  "Sources/oracle_create_DQ_PROFILE_COLUMN_VIEWS.sql",
  "Sources/oracle_create_DI_EXCEPTION_STAGE.sql",
  "docker/teste/oracle_create_TST_TABLES.sql"
)

# Comandos dos scripts: sem o cabecalho, sem comentarios de linha e sem o ';' final
sqlCommands <- map(
  .x = ddlScripts,
  .f = function(pathScript){
    scriptText <- str_flatten(readLines(pathScript, encoding = "UTF-8"), collapse = "\n")
    scriptText <- str_remove(scriptText, regex("^\\s*/\\*.*?\\*/", dotall = TRUE))
    scriptText <- str_remove_all(scriptText, regex("^\\s*--.*$", multiline = TRUE))
    scriptCommands <- str_trim(str_split_1(scriptText, ";\\s*(\n|$)"))
    scriptCommands[nzchar(scriptCommands)]
  }
) |>
  unlist()

# Executa os comandos na ordem dos scripts
walk(.x = sqlCommands, .f = DuckdbOracleExecute)
# Tabelas ERR$ das tabelas do mapping: um unico bloco PL/SQL, sem o cabecalho e sem a barra
errorTableBlock <- readLines("Sources/oracle_create_ERR_TABLE.sql", encoding = "UTF-8") |>
  str_flatten(collapse = "\n") |>
  str_remove(regex("^\\s*/\\*.*?\\*/", dotall = TRUE)) |>
  str_remove(regex("\\n/\\s*$")) |>
  str_trim()
DuckdbOracleExecute(errorTableBlock)

# Procedures de perfil da sessao, a base antes das que a chamam: sem o cabecalho e sem a barra
walk(
  .x = c("BASE", "WRITE", "READ"),
  .f = function(sessionProfile){
    procedureBlock <- readLines(
      con = paste0("gpc.templates/oracle_create_procedure_CONFIG_SESSION_OLAP_", sessionProfile, ".sql.template"),
      encoding = "UTF-8"
    ) |>
      str_flatten(collapse = "\n") |>
      str_remove(regex("^\\s*/\\*.*?\\*/", dotall = TRUE)) |>
      str_remove(regex("\\n/\\s*$")) |>
      str_trim()
    DuckdbOracleExecute(procedureBlock)
  }
)
message("Oracle de teste preparado: ", length(sqlCommands), " comandos executados.")

# Esvazia a entrada, o backup e os stores
pathInput <- "/soft/bdq/data/Entrada/extratoresantigos"
unlink(
  c(
    list.files(pathInput, full.names = TRUE),
    list.files("/soft/bdq/backup/csv", full.names = TRUE),
    list.files("/soft/bdq/data/ufrgs/gpc.ingestion", full.names = TRUE)
  ),
  recursive = TRUE
)
dir.create(pathInput, recursive = TRUE, showWarnings = FALSE)

# Layouts e linhas sinteticas das tabelas de teste
source("docker/teste/dados_teste.R")

# Linhas da TST_CONTA em cada mes; em 202610 ela traz a coluna nova OBS_EXTRA
contaLines09 <- c("1;A;10,50;20250115", "2;E;20;20250215", "3;X;30;", "4;A;abc;20250301",
  "5;A;5;20250101", "6;A", "7;AA;1;20250101", "8;E;1234567890123;", "9;A;1;2025-01-15")
contaLines10 <- c("abc;A;11;20250115;x", "2;Z;21;;y", "3;A;5;20250101;z")
contaLines11 <- c("1;A;12;20250115", "2;E;22;", "3;A;6;20250101", "4;E;7,25;")
layoutContaExtra <- bind_rows(
  layoutConta,
  tibble(CAMPO = "OBS_EXTRA", TIPO = "CARACTER", TAM = 10L, DEC = 0L, FORMATO = "")
)

# Linhas da TST_CANAL e da TST_MOVIMENTO em cada mes
canalLines09 <- c("1;Agência", "2;Internet", "3;Caixa eletrônico")
canalLines10 <- c(canalLines09, "4;Correspondente")
canalLines11 <- c(canalLines10, "5;Aplicativo")
movimentoLines09 <- ComposeMovimentoLines("20260901", 1000L)
movimentoLines10 <- ComposeMovimentoLines("20261001", 1200L)
movimentoLines11 <- ComposeMovimentoLines("20261101", 1500L)

# ZIPs de 202609
WriteTestZip(
  zipPath  = file.path(pathInput, "bdqv01_20260901.zip"),
  zipFiles = list(
    tstv01_20260901.txt = contaLines09,
    tstv01_20260901_layout.txt = ComposeTestLayout(layoutConta, contaLines09, "20260901"),
    tstv03_20260901.txt = bordaLines,
    tstv03_20260901_layout.txt = ComposeTestLayout(layoutBorda, bordaLines, "20260901")
  )
)
WriteTestZip(
  zipPath  = file.path(pathInput, "bdqv02_20260901.zip"),
  zipFiles = list(
    tstv02_20260901.txt = canalLines09,
    tstv02_20260901_layout.txt = ComposeTestLayout(layoutCanal, canalLines09, "20260901"),
    tstv04_20260901.txt = movimentoLines09,
    tstv04_20260901_layout.txt = ComposeTestLayout(layoutMovimento, movimentoLines09, "20260901")
  )
)

# ZIPs de 202610; a TST_CONTA traz a coluna nova OBS_EXTRA
WriteTestZip(
  zipPath  = file.path(pathInput, "bdqv01_20261001.zip"),
  zipFiles = list(
    tstv01_20261001.txt = contaLines10,
    tstv01_20261001_layout.txt = ComposeTestLayout(layoutContaExtra, contaLines10, "20261001"),
    tstv03_20261001.txt = c(bordaLines, "12;7;;;;"),
    tstv03_20261001_layout.txt = ComposeTestLayout(layoutBorda, c(bordaLines, "12;7;;;;"),
      "20261001")
  )
)
WriteTestZip(
  zipPath  = file.path(pathInput, "bdqv02_20261001.zip"),
  zipFiles = list(
    tstv02_20261001.txt = canalLines10,
    tstv02_20261001_layout.txt = ComposeTestLayout(layoutCanal, canalLines10, "20261001"),
    tstv04_20261001.txt = movimentoLines10,
    tstv04_20261001_layout.txt = ComposeTestLayout(layoutMovimento, movimentoLines10, "20261001")
  )
)

# ZIPs de 202611, todos validos
WriteTestZip(
  zipPath  = file.path(pathInput, "bdqv01_20261101.zip"),
  zipFiles = list(
    tstv01_20261101.txt = contaLines11,
    tstv01_20261101_layout.txt = ComposeTestLayout(layoutConta, contaLines11, "20261101"),
    tstv03_20261101.txt = c(bordaLines, "12;7;;;;", "13;8;;;;"),
    tstv03_20261101_layout.txt = ComposeTestLayout(layoutBorda,
      c(bordaLines, "12;7;;;;", "13;8;;;;"), "20261101")
  )
)
WriteTestZip(
  zipPath  = file.path(pathInput, "bdqv02_20261101.zip"),
  zipFiles = list(
    tstv02_20261101.txt = canalLines11,
    tstv02_20261101_layout.txt = ComposeTestLayout(layoutCanal, canalLines11, "20261101"),
    tstv04_20261101.txt = movimentoLines11,
    tstv04_20261101_layout.txt = ComposeTestLayout(layoutMovimento, movimentoLines11, "20261101")
  )
)
message("ZIPs do teste gravados em ", pathInput, ".")
