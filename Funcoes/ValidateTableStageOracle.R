#' @title Validar as constraints da _STAGE no Oracle
#'
#' @usage
#' ValidateTableStageOracle(stageTable)
#'
#' @description
#' Habilita as constraints da tabela \code{_STAGE} com \code{EXCEPTIONS INTO}, leva as
#' violações como apontamentos à tabela longa `<TABELA>_FINDING` no DuckDB e conta as
#' linhas reprovadas.
#'
#' @details
#' A tabela de exceções é esvaziada mesmo sem constraints, para que exceção de outra
#' carga não exclua linha desta; cada constraint é habilitada pelo template
#' \code{oracle_alter_table_stage_constraint_enable.sql}, seguindo depois de cada violação.
#' As exceções, ligadas pelo \code{ROWID} ao \code{LINE_NUMBER}, entram na tabela longa
#' pelo template \code{duckdb_insert_data_finding_exception.sql}, com a regra igual ao
#' nome da constraint original da oficial ou, nas regras da \code{_STAGE}, a
#' \code{NOT_NULL}, \code{LENGTH} ou \code{PRECISION}, e a coluna quando a regra tem uma.
#' As linhas reprovadas são as linhas da \code{_STAGE} com exceção.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ValidateTableStageOracle, code = FALSE), "ValidateTableStageOracle")`
#'
#' @param stageTable \code{tibble} devolvido por \code{\link{CopyTableStageOracle}},
#'   com \code{STAGE_CONSTRAINTS} (lista).
#'
#' @return O \code{stageTable} sem \code{STAGE_CONSTRAINTS} e acrescido de
#'   \code{EXCEPTION_ROW_COUNT}.
#'
#' @seealso \code{\link{CopyTableStageOracle}}, \code{\link{PublishAudit}},
#'   \code{\link{PublishProfile}}
#'
#' @references
#' Oracle (2024). Database SQL Language Reference 19c: constraint (exceptions_clause).
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/sqlrf/constraint.html}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' stageExceptions <- ValidateTableStageOracle(stageTable = stageTable)
#' }
#'
#' @export
ValidateTableStageOracle <- function(stageTable){

  ## Valida as constraints da _STAGE e registra as linhas que as violam
  LoggerPipelineBlock("Valida as constraints da _STAGE e registra as linhas que as violam")

  # Constraints criadas desabilitadas na _STAGE
  stageConstraints <- stageTable$STAGE_CONSTRAINTS[[1L]]

  # Tabela com constraints a validar
  hasConstraints <- (nrow(stageConstraints) > 0L)

  # Esvazia a tabela de excecoes, mesmo sem constraints, e habilita cada constraint com EXCEPTIONS INTO, seguindo depois de cada violacao
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_alter_table_stage_constraint_enable.sql",
    tagsTemplate = list(tag_table_name = stageTable$TABLE_NAME)
  )

  ## Acrescenta a tabela longa os apontamentos das excecoes da _STAGE, ligadas pelo ROWID ao LINE_NUMBER
  LoggerPipelineBlock("Acrescenta a tabela longa os apontamentos das excecoes da _STAGE, ligadas pelo ROWID ao LINE_NUMBER")

  # Regras das constraints no formato do VALUES do DuckDB
  constraintRules <- paste0(
    "('",
    stageConstraints$CONSTRAINT_NAME,
    "', '",
    stageConstraints$RULE,
    "', ",
    fifelse(
      test = is.na(stageConstraints$COLUMN_NAME),
      yes = "NULL::VARCHAR",
      no = paste0("'", stageConstraints$COLUMN_NAME, "'")
    ),
    ", ",
    fifelse(
      test = is.na(stageConstraints$ORIGINAL_NAME),
      yes = "NULL::VARCHAR",
      no = paste0("'", stageConstraints$ORIGINAL_NAME, "'")
    ),
    ")"
  )

  # Grava as excecoes na tabela longa
  if(hasConstraints){
    # Excecoes lidas do Oracle em tabela propria no cliente
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_create_table_data_exception.sql",
      tagsTemplate = list(
        tag_table_name = stageTable$TABLE_NAME,
        tag_constraint_rules = stri_flatten(
          str = constraintRules,
          collapse = ",\n  "
        )
      )
    )

    # Excecoes acrescentadas aos apontamentos no servidor Quack
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_insert_data_finding_exception.sql",
      tagsTemplate = list(tag_table_name = stageTable$TABLE_NAME),
      quackCatalog = "dk"
    )
  }

  ## Conta as linhas da _STAGE reprovadas pelas constraints
  LoggerPipelineBlock("Conta as linhas da _STAGE reprovadas pelas constraints")

  # Nenhuma linha reprovada sem constraints
  exceptionRowCount <- as.integer64(0L)

  # Linhas distintas com excecao
  if(hasConstraints){
    exceptionRowCount <- Db(
      tableName = paste0("dk.INGESTION.", stageTable$TABLE_NAME, "_EXCEPTION"),
      exibirTabela = FALSE
    ) |>
      distinct(LINE_NUMBER) |>
      count() |>
      DbPull("n") |>
      as.integer64()
  }

  ## Registra as excecoes no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra as excecoes no log do pipeline",
    TABLE_NAME = stageTable$TABLE_NAME,
    EXCEPTION_ROW_COUNT = as.character(exceptionRowCount)
  )

  ## Monta a _STAGE validada: _STAGE carregada e linhas reprovadas pelas constraints
  LoggerPipelineBlock("Monta a _STAGE validada: _STAGE carregada e linhas reprovadas pelas constraints")
  stageExceptions <- stageTable |>
    select(-STAGE_CONSTRAINTS) |>
    mutate(EXCEPTION_ROW_COUNT = exceptionRowCount)

  # Retorna a _STAGE validada
  return(stageExceptions)
}
####
## Fim
#
