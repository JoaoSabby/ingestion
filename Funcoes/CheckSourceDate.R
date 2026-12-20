#' @title Conferir o mês de cada linha do TXT
#'
#' @usage
#' CheckSourceDate(dataFinding, columnMapping)
#'
#' @description
#' Nó da fase Validation. Quando o TXT traz `DATA_REFERENCIA`, aponta cada linha cujo mês
#' difere do mês da carga, com a regra `DATA_REFERENCIA`.
#'
#' @details
#' Confere todas as linhas da tabela tipada contra o mês da carga, por
#' `duckdb_insert_DATA_FINDING_DATE.sql`, e acrescenta as divergências à tabela longa de
#' apontamentos. A data que não converteu já foi apontada como `CONVERSION`. Quando o TXT
#' não traz a coluna, nada é conferido (no APPEND a coluna entra com o mês da carga), salvo
#' quando ela é virtual no Oracle: o mês de cada linha vem da coluna de origem.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(CheckSourceDate, code = FALSE), "CheckSourceDate")`
#'
#' @param dataFinding `tibble` devolvido por \code{\link{DetectDataFinding}}.
#' @param columnMapping `tibble` devolvido por \code{\link{ComposeColumnMapping}}.
#'
#' @return `dataFinding` com `FINDING_ROW_COUNT` atualizado.
#'
#' @seealso \code{\link{DetectDataFinding}}, \code{\link{CheckDataCount}}
#'
#' @references
#' Nenhuma referência verificável identificada.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' sourceDate <- CheckSourceDate(
#'   dataFinding = dataFinding,
#'   columnMapping = columnMapping
#' )
#' }
#'
#' @export
CheckSourceDate <- function(dataFinding, columnMapping){

  ## Aponta as linhas do TXT com mes diferente do mes da carga
  LoggerPipelineBlock("Aponta as linhas do TXT com mes diferente do mes da carga")

  # TXT com a coluna DATA_REFERENCIA
  hasMonthColumn <- ("DATA_REFERENCIA" %in% columnMapping$COLUMN_NAME) ||
    any(columnMapping$IS_MONTH_SOURCE)

  # Acrescenta as divergencias a tabela de apontamentos
  if(hasMonthColumn){
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_insert_DATA_FINDING_DATE.sql",
      quackCatalog = "dk",
      tagsTemplate = list(
        tag_table_name = dataFinding$TABLE_NAME,
        tag_data_referencia = as.character(dataFinding$DATA_REFERENCIA)
      )
    )
  }

  ## Conta as linhas com apontamento
  LoggerPipelineBlock("Conta as linhas com apontamento")
  findingRowCount <- Db(
    tableName = paste0("dk.INGESTION.", dataFinding$TABLE_NAME, "_FINDING"),
    exibirTabela = FALSE
  ) |>
    distinct(LINE_NUMBER) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  ## Registra a conferencia no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a conferencia no log do pipeline",
    MONTH_COLUMN = hasMonthColumn,
    FINDING_ROW_COUNT = as.character(findingRowCount)
  )

  ## Monta a conferencia: apontamentos com a contagem atualizada
  LoggerPipelineBlock("Monta a conferencia: apontamentos com a contagem atualizada")
  sourceDate <- dataFinding |>
    mutate(FINDING_ROW_COUNT = findingRowCount)

  # Retorna a conferencia do mes
  return(sourceDate)
}
####
## Fim
#
