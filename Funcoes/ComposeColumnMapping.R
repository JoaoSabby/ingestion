#' @title Compor o mapeamento das colunas da origem ao destino
#'
#' @usage
#' ComposeColumnMapping(sourceLayout, tableStructure)
#'
#' @description
#' Nó da fase Contract. Monta o guia da carga: uma linha por coluna do TXT, na ordem do
#' arquivo, com o tipo no layout, o tipo no motor de processamento e o tipo, o tamanho e os
#' CHECKs da coluna no Oracle.
#'
#' @details
#' Os tipos vêm do layout (`CARACTER` > `VARCHAR`, `NUMERICO` > `DECIMAL(p,s)`, `DATA` >
#' `DATE`, `DATAHORA` > `TIMESTAMP`); coluna `VARCHAR2` ou `CHAR` no Oracle é sempre
#' `VARCHAR` no motor. O tratamento de texto (maiúsculas, sem acento, espaços e
#' caracteres fora da lista) vale só nas colunas `VARCHAR2` e `CHAR` do dicionário do Oracle
#' sem annotation `HASH` (`IS_TEXT_CLEANSED`).
#'
#' Coluna do TXT ausente no Oracle reprova a carga (`EXTRA_COLUMN`): a função interrompe
#' com erro. O mapeamento é guardado no store pelo formato do nó.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ComposeColumnMapping, code = FALSE), "ComposeColumnMapping")`
#'
#' @param sourceLayout `tibble` devolvido por \code{\link{LoadSourceLayout}}.
#' @param tableStructure `tibble` devolvido por \code{\link{ReadTableStructureOracle}}.
#'
#' @return `tibble` com uma linha por coluna do TXT: `TABLE_CODE`, `DATA_REFERENCIA`,
#'   `TABLE_NAME`, `COLUMN_POSITION`, `COLUMN_NAME`, `TXT_TYPE`, `TXT_SIZE`, `TXT_DEC`,
#'   `TXT_FORMAT`, `DUCKDB_TYPE`, `ORACLE_TYPE`, `ORACLE_SIZE`, `ORACLE_DEC`,
#'   `ORACLE_COLUMN_CHECK` (CHECKs da coluna separados por vírgula), `IS_TEXT_CLEANSED` e
#'   `IS_MONTH_SOURCE` (coluna de origem da `DATA_REFERENCIA` virtual).
#'
#' @seealso \code{\link{LoadSourceData}}, \code{\link{CastDataType}},
#'   \code{\link{DetectDataFinding}}
#'
#' @references
#' ISO/IEC 11179-3:2023. Information technology: Metadata registries (MDR), Part 3.
#'
#' DAMA International (2017). DAMA-DMBOK, 2. ed., cap. 8 (Data Integration and
#' Interoperability). Technics Publications.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' columnMapping <- ComposeColumnMapping(
#'   sourceLayout = sourceLayout,
#'   tableStructure = tableStructure
#' )
#' }
#'
#' @export
ComposeColumnMapping <- function(sourceLayout, tableStructure){

  ## Resume as colunas do Oracle: tipo, tamanho, escala, CHECKs e marca de hash
  LoggerPipelineBlock("Resume as colunas do Oracle: tipo, tamanho, escala, CHECKs e marca de hash")

  # CHECKs de cada coluna, separados por virgula
  columnChecks <- tableStructure$CHECKS[[1L]] |>
    filter(!is.na(CHECK_COLUMN)) |>
    summarise(
      ORACLE_COLUMN_CHECK = str_flatten(
        string = CONSTRAINT_NAME,
        collapse = ", "
      ),
      .by = CHECK_COLUMN
    ) |>
    rename(COLUMN_NAME = CHECK_COLUMN)

  # Colunas do Oracle no formato do mapeamento
  oracleColumns <- tableStructure$COLUMNS[[1L]] |>
    transmute(
      COLUMN_NAME,
      ORACLE_TYPE = DATA_TYPE,
      ORACLE_SIZE = fifelse(
        test = DATA_TYPE == "NUMBER",
        yes = as.integer(DATA_PRECISION),
        no = as.integer(CHAR_LENGTH)
      ),
      ORACLE_DEC = as.integer(DATA_SCALE),
      IS_TEXT_CLEANSED = (TYPE_FAMILY == "TEXT") & !IS_HASH
    ) |>
    left_join(
      y = columnChecks,
      by = "COLUMN_NAME"
    )

  ## Liga cada coluna do TXT a coluna do Oracle de mesmo nome
  LoggerPipelineBlock("Liga cada coluna do TXT a coluna do Oracle de mesmo nome")
  columnMapping <- sourceLayout |>
    transmute(
      TABLE_CODE,
      DATA_REFERENCIA,
      TABLE_NAME,
      COLUMN_POSITION = seq_len(n()),
      COLUMN_NAME,
      TXT_TYPE = DATA_TYPE,
      TXT_SIZE = DATA_LENGTH,
      TXT_DEC = DATA_SCALE,
      TXT_FORMAT = DATE_FORMAT,
      LAYOUT_TYPE = DUCKDB_TYPE
    ) |>
    left_join(
      y = oracleColumns,
      by = "COLUMN_NAME"
    )

  ## Confere que o arquivo nao traz coluna ausente na tabela de destino (EXTRA_COLUMN)
  LoggerPipelineBlock("Confere que o arquivo nao traz coluna ausente na tabela de destino (EXTRA_COLUMN)")

  # Colunas do TXT que a tabela de destino nao tem
  extraColumns <- columnMapping$COLUMN_NAME[is.na(columnMapping$ORACLE_TYPE)]

  # Arquivo com coluna nova, que reprova a carga
  hasExtraColumns <- (length(extraColumns) > 0L)

  # Interrompe quando o arquivo traz coluna nova
  if(hasExtraColumns){
    cli_abort("EXTRA_COLUMN: colunas do TXT ausentes em {.val {sourceLayout$TABLE_NAME[1L]}}: {.val {extraColumns}}.")
  }

  ## Define o tipo no motor: texto do Oracle e VARCHAR, os demais pelo layout
  LoggerPipelineBlock("Define o tipo no motor: texto do Oracle e VARCHAR, os demais pelo layout")
  columnMapping <- columnMapping |>
    mutate(
      DUCKDB_TYPE = fifelse(
        test = ORACLE_TYPE %in% c("VARCHAR2", "CHAR"),
        yes = "VARCHAR",
        no = LAYOUT_TYPE
      ),
      IS_TEXT_CLEANSED = fcoalesce(IS_TEXT_CLEANSED, FALSE),
      IS_MONTH_SOURCE = fcoalesce(COLUMN_NAME == tableStructure$MONTH_SOURCE_COLUMN, FALSE)
    ) |>
    select(
      TABLE_CODE,
      DATA_REFERENCIA,
      TABLE_NAME,
      COLUMN_POSITION,
      COLUMN_NAME,
      TXT_TYPE,
      TXT_SIZE,
      TXT_DEC,
      TXT_FORMAT,
      DUCKDB_TYPE,
      ORACLE_TYPE,
      ORACLE_SIZE,
      ORACLE_DEC,
      ORACLE_COLUMN_CHECK,
      IS_TEXT_CLEANSED,
      IS_MONTH_SOURCE
    )

  ## Registra o mapeamento no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra o mapeamento no log do pipeline",
    COLUMN_COUNT = nrow(columnMapping),
    TEXT_CLEANSED_COUNT = sum(columnMapping$IS_TEXT_CLEANSED)
  )

  # Retorna o mapeamento das colunas da origem ao destino
  return(columnMapping)
}
####
## Fim
#
