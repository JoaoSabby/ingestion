#' @title Conferência do ambiente de teste do gpc.ingestion
#'
#' @description
#' Confere, dentro do contêiner `ludu`, que cada dependência do teste integrado responde:
#' pacotes R, DuckDB e extensões, servidores Quack, Oracle, Valkey e `wc`.
#'
#' @details
#' Executado pelo `docker/teste/iniciar_ambiente_teste.sh`, depois do
#' `docker/teste/preparar_teste.R`:
#'
#' ```bash
#' docker compose exec ludu Rscript docker/teste/conferir_ambiente.R
#' ```
#'
#' | Conferência | Critério |
#' | --- | --- |
#' | Pacotes R | o `_Setup.R` carrega todos os pacotes do pipeline |
#' | DuckDB | pacote `duckdb` na versão 2.0.1 |
#' | Extensões | `quack`, `oracle`, `oraduck` e `encodings` carregadas |
#' | Quack `dk` e `im` | grava, lê e remove uma tabela de uma linha em cada servidor |
#' | Oracle pela extensão `oracle` | as quatro tabelas `DI_INGEST_*` no schema `BDQ` |
#' | Oracle pelo `ROracle` | `SELECT` em `DUAL` com o driver nativo |
#' | Valkey | `PING` pelo socket devolve `PONG` |
#' | `wc` | `CountLinesTxt()` conta 3 linhas num arquivo sem quebra no fim |
#'
#' Mostra uma linha por conferência e encerra com erro se alguma falhar.
#'
#' @references
#' DuckDB, duckdb_extensions. \url{https://duckdb.org/docs/stable/sql/meta/duckdb_table_functions}
#'
#' Valkey, PING. \url{https://valkey.io/commands/ping/}
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Pacotes e funcoes do projeto; falha aqui quando falta algum pacote
source("/soft/bdq/link/ufrgs/gpc.ingestion/_Setup.R")

# Extensoes carregadas na conexao do DuckDB
loadedExtensions <- DuckdbGetQuery(
  "SELECT extension_name FROM duckdb_extensions() WHERE loaded"
)$extension_name

# Tabelas de controle da ingestao no Oracle, pela extensao oracle
ingestTables <- DuckdbOracleQuery(
  "SELECT COUNT(*) AS N FROM USER_TABLES WHERE TABLE_NAME LIKE 'DI\\_INGEST\\_%' ESCAPE '\\'"
)$N

# Consulta ao Oracle pelo driver ROracle
roracleRows <- dbGetQuery(
  dbConnect(
    Oracle(),
    username = Sys.getenv("ORACLE_USER"),
    password = Sys.getenv("ORACLE_PASSWORD"),
    dbname = paste0("//", Sys.getenv("ORACLE_HOST"), ":", Sys.getenv("ORACLE_PORT"), "/",
      Sys.getenv("ORACLE_SERVICE"))
  ),
  "SELECT 1 AS N FROM DUAL"
)$N

# Ida e volta em cada servidor Quack: grava, le e remove uma tabela de uma linha
quackChecks <- map_lgl(
  .x = c("dk", "im"),
  .f = function(quackCatalog){
    checkTable <- paste0(quackCatalog, ".main.CHECK_ENVIRONMENT")
    DuckdbExecute(paste0("CREATE OR REPLACE TABLE ", checkTable, " AS SELECT 42 AS N"))
    quackValue <- DuckdbGetQuery(paste0("SELECT N FROM ", checkTable))$N
    DuckdbExecute(paste0("DROP TABLE ", checkTable))
    identical(as.integer(quackValue), 42L)
  }
)

# Arquivo de tres linhas sem quebra de linha no fim, contado pelo wc
txtFile <- tempfile(fileext = ".txt")
writeBin(charToRaw("a\nb\nc"), txtFile)

# Uma linha por conferencia
environmentChecks <- tibble(
  CHECK_NAME = c(
    "duckdb 2.0.1",
    "extensoes quack, oracle, oraduck e encodings",
    "Quack dk",
    "Quack im",
    "Oracle pela extensao oracle",
    "Oracle pelo ROracle",
    "Valkey",
    "wc",
    "Voila 1.2.0"
  ),
  IS_OK = c(
    as.character(packageVersion("duckdb")) == "2.0.1",
    all(c("quack", "oracle", "oraduck", "encodings") %in% loadedExtensions),
    quackChecks,
    ingestTables == 4,
    roracleRows == 1,
    ValkeyConnection()$PING() == "PONG",
    CountLinesTxt(txtFile) == 3L,
    fromJSON("http://127.0.0.1:8765/api/state")$voila == "1.2.0"
  )
)
print(environmentChecks)

# Interrompe quando alguma conferencia falhou
if(!all(environmentChecks$IS_OK)){
  cli_abort("Ambiente incompleto: {environmentChecks$CHECK_NAME[!environmentChecks$IS_OK]}.")
}
message("AMBIENTE PRONTO: todas as conferencias passaram.")

####
## Fim
#
