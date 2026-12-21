#' @title Detectar os apontamentos da leitura e da conversão
#'
#' @usage
#' DetectDataFinding(dataType, columnMapping)
#'
#' @description
#' Primeiro nó da fase Validation. Cria a tabela longa de apontamentos
#' `dk.INGESTION.<TABELA>_FINDING`, com uma linha por apontamento (`LINE_NUMBER`, `RULE`,
#' `COLUMN_NAME` e `OBSERVED_VALUE`), a partir da tabela de leitura e da tabela tipada.
#'
#' @details
#' Regras, todas pelo layout do TXT e pelo mapeamento. `CONVERSION` e `ENCODING` são
#' marcadas pela \code{\link{CastDataType}} na coluna `LINE_FINDINGS` da tabela tipada, na
#' mesma leitura da conversão, e aqui só são desdobradas:
#'
#' - **FIELD_COUNT**: quantidade de campos diferente do layout; a linha foi rejeitada na
#'   leitura e só tem esse apontamento.
#' - **CONVERSION**: valor não nulo que não converte no tipo do layout, número com casas
#'   decimais não nulas além da escala, ou fração de segundo não nula além do sexto dígito.
#' - **ENCODING**: texto tratado com caractere de substituição (U+FFFD) ou `?` entre letras
#'   no texto bruto, sinal de erro de codificação.
#'
#' Toda linha com apontamento sai da carga, vai para a `DI_INGEST_AUDIT` e conta no limite
#' de rejeitadas. As regras seguintes (`DATA_REFERENCIA`, `DUPLICATE_KEY` e as constraints da
#' `_STAGE`) acrescentam linhas à mesma tabela por `INSERT`. Os nós que escrevem nela rodam
#' em sequência.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(DetectDataFinding, code = FALSE), "DetectDataFinding")`
#'
#' @param dataType `tibble` devolvido por \code{\link{CastDataType}}.
#' @param columnMapping `tibble` devolvido por \code{\link{ComposeColumnMapping}}.
#'
#' @return `dataType` acrescido de `FINDING_ROW_COUNT` (`integer64`, linhas com
#'   apontamento).
#'
#' @seealso \code{\link{CheckSourceDate}}, \code{\link{ValidateTableBatch}},
#'   \code{\link{PublishAudit}}
#'
#' @references
#' ISO 8000-8:2015. Data quality, Part 8: Information and data quality: Concepts and
#' measuring.
#'
#' The Unicode Consortium. The Unicode Standard, Specials (U+FFFD REPLACEMENT CHARACTER).
#' \url{https://www.unicode.org/charts/PDF/UFFF0.pdf}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' dataFinding <- DetectDataFinding(
#'   dataType = dataType,
#'   columnMapping = columnMapping
#' )
#' }
#'
#' @export
DetectDataFinding <- function(dataType, columnMapping){

  ## Cria a tabela longa de apontamentos: quantidade de campos da leitura e apontamentos da tipagem
  LoggerPipelineBlock(
    "Cria a tabela longa de apontamentos: quantidade de campos da leitura e apontamentos da tipagem"
  )
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_create_table_data_finding.sql",
    quackCatalog = "dk",
    tagsTemplate = list(
      tag_table_name = dataType$TABLE_NAME,
      tag_field_count = nrow(columnMapping)
    )
  )

  ## Conta as linhas com apontamento
  LoggerPipelineBlock("Conta as linhas com apontamento")
  findingRowCount <- Db(
    tableName = paste0("dk.INGESTION.", dataType$TABLE_NAME, "_FINDING"),
    exibirTabela = FALSE
  ) |>
    distinct(LINE_NUMBER) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  ## Registra os apontamentos no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra os apontamentos no log do pipeline",
    FINDING_ROW_COUNT = as.character(findingRowCount)
  )

  ## Monta os apontamentos: tipagem e linhas com apontamento
  LoggerPipelineBlock("Monta os apontamentos: tipagem e linhas com apontamento")
  dataFinding <- dataType |>
    mutate(FINDING_ROW_COUNT = findingRowCount)

  # Retorna os apontamentos da leitura e da conversao
  return(dataFinding)
}
####
## Fim
#
