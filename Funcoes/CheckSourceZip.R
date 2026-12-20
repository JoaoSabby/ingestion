#' @title Conferir o ZIP de origem e seus arquivos
#'
#' @usage
#' CheckSourceZip()
#'
#' @description
#' Primeiro nó da fase Setup. Confere que o
#' ZIP da tabela no mês existe e que contém o arquivo de dados e o arquivo de layout da
#' tabela, e devolve a descrição da carga.
#'
#' @details
#' A tabela e o mês vêm de `ConfigGet("pipeline_ingestion_table")`, gravado pela
#' \code{\link{RunPipeline}}. Os nomes esperados dentro do ZIP seguem os padrões
#' `data_file_name` e `layout_file_name` do `config.yaml`, com o código da tabela em
#' minúsculas e o mês no formato `AAAAMMDD`
#' (por exemplo, `bigve1_20261101.txt` e `bigve1_20261101_layout.txt`).
#'
#' O índice do ZIP é lido com `zip_list()`, sem descompactar. A função interrompe com
#' erro quando o ZIP não existe ou quando falta um dos dois arquivos. Os caminhos
#' conferidos são gravados no log do pipeline.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(CheckSourceZip, code = FALSE), "CheckSourceZip")`
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `TABLE_NAME`, `DATA_REFERENCIA`
#'   (`Date`), `LOAD_MODE`, `SOURCE_ZIP` (caminho do ZIP), `DATA_ENTRY` e
#'   `LAYOUT_ENTRY` (nomes dos arquivos dentro do ZIP).
#'
#' @seealso \code{\link{CheckSourceZipHash}}, \code{\link{CheckTableOracle}},
#'   \code{\link[zip]{zip_list}}
#'
#' @references
#' PKWARE. APPNOTE.TXT: .ZIP File Format Specification.
#' \url{https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT}
#'
#' zip: Cross-Platform zip Compression. \url{https://r-lib.github.io/zip/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' sourceZip <- CheckSourceZip()
#' }
#'
#' @export
CheckSourceZip <- function(){

  ## Identifica a tabela e o mes da carga em andamento
  LoggerPipelineBlock("Identifica a tabela e o mes da carga em andamento")
  ingestionTable <- ConfigGet("pipeline_ingestion_table")

  # Codigo da tabela, que inicia o nome dos arquivos no ZIP
  tableCode <- ingestionTable$TABLE_CODE

  # Mes de referencia da carga
  dataReferencia <- as_date(ingestionTable$DATA_REFERENCIA)

  # Caminho do ZIP de origem
  zipPath <- ingestionTable$SOURCE_ZIP

  # Nome do ZIP para as mensagens
  zipName <- basename(zipPath)

  ## Confere a existencia do ZIP de origem
  LoggerPipelineBlock("Confere a existencia do ZIP de origem")

  # ZIP presente no caminho registrado
  isSourceZip <- file.exists(zipPath)

  # Interrompe quando o ZIP nao existe
  if(!isSourceZip){
    cli_abort("ZIP inexistente: {.path {zipPath}}.")
  }

  ## Confere os arquivos de dados e de layout da tabela dentro do ZIP
  LoggerPipelineBlock("Confere os arquivos de dados e de layout da tabela dentro do ZIP")

  # Mes de referencia no formato AAAAMMDD dos nomes de arquivo
  referenceText <- str_remove_all(as.character(dataReferencia), "-")

  # Nome do arquivo de dados pelo padrao do config.yaml
  dataEntry <- glue(
    ConfigGet("data_file_name"),
    table_code = str_to_lower(tableCode),
    data_referencia = referenceText
  )

  # Nome do arquivo de layout pelo padrao do config.yaml
  layoutEntry <- glue(
    ConfigGet("layout_file_name"),
    table_code = str_to_lower(tableCode),
    data_referencia = referenceText
  )

  # Nomes dos arquivos contidos no ZIP, lidos do indice sem descompactar
  zipEntries <- zip_list(zipPath)$filename

  # Arquivo de dados presente no ZIP
  hasDataEntry <- (dataEntry %in% zipEntries)

  # Arquivo de layout presente no ZIP
  hasLayoutEntry <- (layoutEntry %in% zipEntries)

  # Interrompe quando o ZIP nao tem o arquivo de dados da tabela
  if(!hasDataEntry){
    cli_abort("ZIP {.file {zipName}} sem o arquivo de dados {.file {dataEntry}}.")
  }

  # Interrompe quando o ZIP nao tem o arquivo de layout da tabela
  if(!hasLayoutEntry){
    cli_abort("ZIP {.file {zipName}} sem o arquivo de layout {.file {layoutEntry}}.")
  }

  ## Registra as dependencias conferidas no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra as dependencias conferidas no log do pipeline",
    SOURCE_ZIP = zipPath,
    DATA_ENTRY = dataEntry,
    LAYOUT_ENTRY = layoutEntry
  )

  ## Monta a descricao do ZIP da carga: tabela, mes, modo de carga, ZIP e arquivos do ZIP
  LoggerPipelineBlock("Monta a descricao do ZIP da carga: tabela, mes, modo de carga, ZIP e arquivos do ZIP")
  sourceZip <- tibble(
    TABLE_CODE = tableCode,
    TABLE_NAME = ingestionTable$TABLE_NAME,
    DATA_REFERENCIA = dataReferencia,
    LOAD_MODE = ingestionTable$LOAD_MODE,
    SOURCE_ZIP = zipPath,
    DATA_ENTRY = as.character(dataEntry),
    LAYOUT_ENTRY = as.character(layoutEntry)
  )

  # Retorna a descricao do ZIP da carga
  return(sourceZip)
}
####
## Fim
#
