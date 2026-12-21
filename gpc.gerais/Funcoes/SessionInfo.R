SessionInfo <- function(){

  ## Le o lancamento do R: comando, alocador de memoria e afinidade de CPU

  # Comando que lancou o R, gravado pelo wrapper de inicializacao
  launchCommand <- Sys.getenv("R_LAUNCH_CMD")

  # Caminho real do alocador pre-carregado; o link latest esconde a versao
  preloadPath <- normalizePath(Sys.getenv("LD_PRELOAD"), mustWork = FALSE)

  # Versao do mimalloc tirada da pasta /opt/hpc/mimalloc/<versao>
  mimallocVersion <- str_match(preloadPath, "mimalloc/([^/]+)/")[, 2L]

  # Versao do pacote numactl do sistema; sem rpm ou sem numactl, fica NA
  numactlVersion <- NA_character_

  # numactl instalado e rpm disponivel para a consulta
  isNumactlPackage <- nzchar(Sys.which("rpm")) && nzchar(Sys.which("numactl"))

  # Consulta o rpm quando o numactl existe
  if(isNumactlPackage){
    numactlVersion <- system2(
      command = "rpm",
      args = c("-q", "--qf", "%{VERSION}-%{RELEASE}", "numactl"),
      stdout = TRUE
    )
  }

  ## Le a sessao do R: versao, bibliotecas de algebra linear e sistema
  rSession <- sessionInfo()

  ## Le a versao dos bancos de dados

  # Versao completa do Oracle
  oracleVersion <- Db(
    tableName = "PRODUCT_COMPONENT_VERSION",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(str_like(PRODUCT, "Oracle Database%")) |>
    DbPull(
      columnName = "VERSION_FULL",
      logger = FALSE
    )

  # Versao do DuckDB
  duckdbVersion <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_duckdb_version.sql",
    logger = FALSE
  )

  # Versao do Valkey, so quando ele guarda a configuracao
  valkeyVersion <- NA_character_

  # Valkey em uso como armazenamento da configuracao
  isValkeyStore <- (Sys.getenv("R_DB_KEY_VALUE") == "valkey")

  # Le a secao server do INFO do Valkey
  if(isValkeyStore){
    valkeyVersion <- str_match(
      ValkeyConnection()$INFO("server"),
      "valkey_version:([^\r\n]+)"
    )[, 2L]
  }

  ## Monta o ambiente de execucao
  sessionEnvironment <- list(
    R_LAUNCH_CMD = launchCommand,
    MIMALLOC_VERSION = mimallocVersion,
    NUMACTL_VERSION = numactlVersion,
    R_VERSION = rSession$R.version$version.string,
    BLAS = rSession$BLAS,
    LAPACK = rSession$LAPACK,
    RUNNING = rSession$running,
    ORACLE_VERSION = first(oracleVersion),
    DUCKDB_VERSION = duckdbVersion$DUCKDB_VERSION,
    VALKEY_VERSION = valkeyVersion
  )

  # Retorna o ambiente de execucao
  return(sessionEnvironment)
}
####
## Fim
#
