#' @title Carregar o TXT de dados no motor de processamento
#'
#' @usage
#' LoadSourceData(sourceDataFile, columnMapping)
#'
#' @description
#' Primeiro nó da fase Staging. Lê o TXT de dados linha a linha em
#' `dk.INGESTION.<TABELA>_SOURCE`, com o número da linha física, o registro bruto, a
#' quantidade de campos e um campo de texto por coluna do layout. Não converte nem trata
#' nada.
#'
#' @details
#' A leitura é feita pelo template `duckdb_create_table_source_data.sql`: o `read_csv` lê
#' a linha inteira (delimitador `chr(31)`, sem aspas), numerada por `row_number()` com a
#' ordem de inserção preservada, de modo que `LINE_NUMBER` é a linha física do arquivo,
#' inclusive com linhas em branco no meio. Os campos são separados por `;`; linha em branco
#' não é registro e fica fora da tabela. `max_line_size` e `buffer_size` vêm de
#' `read_max_line_size` e `read_buffer_size` do `config.yaml`. Byte fora de UTF-8
#' interrompe a leitura.
#'
#' A linha com quantidade de campos diferente do layout fica na tabela e é apontada como
#' rejeitada na leitura pela \code{\link{DetectDataFinding}}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(LoadSourceData, code = FALSE), "LoadSourceData")`
#'
#' @param sourceDataFile `tibble` devolvido por \code{\link{ExtractSourceDataFile}}.
#' @param columnMapping `tibble` devolvido por \code{\link{ComposeColumnMapping}}.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `LOAD_MODE`, `ID_DI_INGEST_RUN`, `ID_DI_INGEST_MANIFEST`, `FILE_PATH` e
#'   `SOURCE_ROW_COUNT` (`integer64`, linhas não vazias lidas).
#'
#' @seealso \code{\link{CastDataType}}, \code{\link{DetectDataFinding}},
#'   \code{\link{CheckDataCount}}
#'
#' @references
#' DuckDB Foundation. CSV Import.
#' \url{https://duckdb.org/docs/stable/data/csv/overview}
#'
#' Shafranovich, Y. (2005). RFC 4180: Common Format and MIME Type for Comma-Separated
#' Values (CSV) Files. \url{https://www.rfc-editor.org/rfc/rfc4180}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' sourceData <- LoadSourceData(
#'   sourceDataFile = sourceDataFile,
#'   columnMapping = columnMapping
#' )
#' }
#'
#' @export
LoadSourceData <- function(sourceDataFile, columnMapping){

  ## Preserva a ordem do arquivo na leitura, base da numeracao das linhas
  LoggerPipelineBlock("Preserva a ordem do arquivo na leitura, base da numeracao das linhas")

  # Liga a preservacao da ordem de insercao
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_set_preserve_insertion_order.sql",
    tagsTemplate = list(tag_preserve_insertion_order = "TRUE")
  )

  # Desliga a preservacao ao sair, mesmo com erro
  on.exit(
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_set_preserve_insertion_order.sql",
      tagsTemplate = list(tag_preserve_insertion_order = "FALSE")
    ),
    add = TRUE
  )

  ## Monta o campo de texto de cada coluna do layout, na ordem do arquivo
  LoggerPipelineBlock("Monta o campo de texto de cada coluna do layout, na ordem do arquivo")
  sourceExpressions <- paste0(
    "FIELDS[",
    columnMapping$COLUMN_POSITION,
    "] AS \"",
    columnMapping$COLUMN_NAME,
    "\""
  )

  ## Le o TXT na tabela de leitura do schema de trabalho
  LoggerPipelineBlock("Le o TXT na tabela de leitura do schema de trabalho")

  # Nome do TXT para a mensagem
  sourceFileName <- sourceDataFile$SOURCE_FILE

  # Recria a tabela de leitura; byte fora de UTF-8 interrompe a leitura
  try_fetch(
    expr = DuckdbExecuteTemplate(
      fileTemplate = "duckdb_create_table_source_data.sql",
      tagsTemplate = list(
        tag_table_name = sourceDataFile$TABLE_NAME,
        tag_txt_file_path = sourceDataFile$FILE_PATH,
        tag_line_delimiter = intToUtf8(31L),
        tag_field_delimiter = ";",
        tag_max_line_size = ConfigGet("read_max_line_size"),
        tag_buffer_size = ConfigGet("read_buffer_size"),
        tag_source_expressions = stri_flatten(
          str = sourceExpressions,
          collapse = ",\n  "
        )
      )
    ),
    error = function(loadError){
      cli_abort(
        message = "Falha na leitura do TXT {.file {sourceFileName}}, que deve estar em UTF-8.",
        parent = loadError
      )
    }
  )

  ## Conta as linhas lidas
  LoggerPipelineBlock("Conta as linhas lidas")
  sourceRowCount <- Db(
    tableName = paste0("dk.INGESTION.", sourceDataFile$TABLE_NAME, "_SOURCE"),
    exibirTabela = FALSE
  ) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  ## Registra a leitura no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a leitura no log do pipeline",
    SOURCE_FILE = sourceFileName,
    SOURCE_ROW_COUNT = as.character(sourceRowCount)
  )

  ## Monta a leitura: chave da carga, manifesto, arquivo e linhas lidas
  LoggerPipelineBlock("Monta a leitura: chave da carga, manifesto, arquivo e linhas lidas")
  sourceData <- sourceDataFile |>
    select(
      TABLE_CODE,
      DATA_REFERENCIA,
      TABLE_NAME,
      LOAD_MODE,
      ID_DI_INGEST_RUN,
      ID_DI_INGEST_MANIFEST,
      FILE_PATH
    ) |>
    mutate(SOURCE_ROW_COUNT = sourceRowCount)

  # Retorna a leitura do TXT
  return(sourceData)
}
####
## Fim
#
