#' @title Extrair do ZIP o arquivo de dados da tabela
#'
#' @usage
#' ExtractSourceDataFile(sourceZipHash)
#'
#' @description
#' Extrai do ZIP de origem o TXT de dados da tabela para a pasta `extracted_txt` do store,
#' grava a origem no manifesto e passa a fase para `EXTRACTED`. No modo MERGE, quando o TXT
#' é igual ao da última entrega concluída da tabela, conclui o manifesto sem carga.
#'
#' @details
#' A pasta `<store>/extracted_txt` é o único local autorizado para a extração e é removida
#' pela \code{\link{DropWorkTables}} no Teardown. No reprocesso, o arquivo existente é
#' sobrescrito. O tamanho é lido em bytes como `integer64`, e o hash, calculado por
#' \code{\link{FileSha256}}, identifica o arquivo no manifesto
#' (`oracle_update_DI_INGEST_MANIFEST_extracted.sql`).
#'
#' Arquivo igual (só MERGE): o último manifesto `CONCLUDED` de outro mês da tabela, pelo
#' `DATA_REFERENCIA` mais recente, tem o mesmo `FILE_SHA256`. O manifesto do mês é concluído
#' com as contagens copiadas (`oracle_update_DI_INGEST_MANIFEST_same_file.sql`), a pasta
#' extraída e o schema de trabalho são apagados e `ConfigSet("pipeline_concluded")` recebe
#' `TRUE`. Os nós seguintes são dispensados pela \code{\link{HookOuterOperation}}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ExtractSourceDataFile, code = FALSE), "ExtractSourceDataFile")`
#'
#' @param sourceZipHash `tibble` devolvido por \code{\link{CheckSourceZipHash}}, com
#'   `SOURCE_ZIP`, `DATA_ENTRY` e `ZIP_SHA256`.
#'
#' @return `sourceZipHash` acrescido de `FILE_PATH`, `SOURCE_FILE`, `FILE_SHA256` e
#'   `FILE_SIZE_BYTES` (`integer64`).
#'
#' @seealso \code{\link{ExtractSourceLayoutFile}}, \code{\link{LoadSourceData}},
#'   \code{\link{ReadIngestionResult}}
#'
#' @references
#' zip: Cross-Platform zip Compression. \url{https://r-lib.github.io/zip/}
#'
#' NIST (2015). FIPS PUB 180-4: Secure Hash Standard (SHS).
#' \url{https://doi.org/10.6028/NIST.FIPS.180-4}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' sourceDataFile <- ExtractSourceDataFile(sourceZipHash = sourceZipHash)
#' }
#'
#' @export
ExtractSourceDataFile <- function(sourceZipHash){

  ## Prepara a pasta de extracao no store do pipeline
  LoggerPipelineBlock("Prepara a pasta de extracao no store do pipeline")

  # Pasta dos arquivos extraidos, removida pela DropWorkTables no Teardown
  pathExtract <- file.path(tar_path_store(), "extracted_txt")

  # Cria a pasta quando ainda nao existe
  DirCreate(pathExtract)

  ## Extrai do ZIP o arquivo de dados da tabela
  LoggerPipelineBlock("Extrai do ZIP o arquivo de dados da tabela")

  # Extrai o TXT conferido na Setup; no reprocesso, sobrescreve o arquivo existente
  unzip(
    zipfile = sourceZipHash$SOURCE_ZIP,
    files = sourceZipHash$DATA_ENTRY,
    overwrite = TRUE,
    exdir = pathExtract
  )

  # Caminho do arquivo extraido
  sourceDataPath <- file.path(pathExtract, sourceZipHash$DATA_ENTRY)

  ## Descreve o arquivo extraido: tamanho e hash
  LoggerPipelineBlock("Descreve o arquivo extraido: tamanho e hash")

  # Tamanho do arquivo em bytes, em inteiro de 64 bits
  fileSizeBytes <- as.integer64(file.size(sourceDataPath))

  # Hash SHA-256 do TXT
  fileSha256 <- FileSha256(sourceDataPath)

  ## Grava a origem no manifesto e passa a fase para EXTRACTED
  LoggerPipelineBlock("Grava a origem no manifesto e passa a fase para EXTRACTED")
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_update_DI_INGEST_MANIFEST_extracted.sql",
    tagsTemplate = list(
      tag_data_referencia = as.character(sourceZipHash$DATA_REFERENCIA),
      tag_table_name = sourceZipHash$TABLE_NAME,
      tag_source_zip = stri_replace_all_fixed(
        str = sourceZipHash$SOURCE_ZIP,
        pattern = "'",
        replacement = "''"
      ),
      tag_zip_sha256 = sourceZipHash$ZIP_SHA256,
      tag_source_file = stri_replace_all_fixed(
        str = sourceZipHash$DATA_ENTRY,
        pattern = "'",
        replacement = "''"
      ),
      tag_file_sha256 = fileSha256,
      tag_file_size_bytes = as.character(fileSizeBytes)
    )
  )

  ## Localiza, no MERGE, a ultima entrega concluida da tabela em outro mes
  LoggerPipelineBlock("Localiza, no MERGE, a ultima entrega concluida da tabela em outro mes")

  # Ultimo manifesto concluido; vazio no APPEND ou sem entrega anterior
  lastManifest <- tibble(
    ID_DI_INGEST_MANIFEST = integer(0L),
    FILE_SHA256 = character(0L)
  )

  # No MERGE, le o manifesto concluido de mes mais recente
  if(sourceZipHash$LOAD_MODE == "MERGE"){
    lastManifest <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
      filter(
        TABLE_NAME == !!sourceZipHash$TABLE_NAME,
        DATA_REFERENCIA != !!sourceZipHash$DATA_REFERENCIA,
        INGEST_PHASE == "CONCLUDED"
      ) |>
      arrange(desc(DATA_REFERENCIA)) |>
      head(1L) |>
      select(
        ID_DI_INGEST_MANIFEST,
        FILE_SHA256
      ) |>
      DbCollect()
  }

  # Arquivo de dados igual ao da ultima entrega concluida da tabela
  isSameFile <- nrow(lastManifest) == 1L && identical(
    x = lastManifest$FILE_SHA256,
    y = fileSha256
  )

  ## Arquivo igual: conclui o manifesto com as contagens copiadas, apaga o que o processo criou e marca o pipeline como concluido
  LoggerPipelineBlock("Arquivo igual: conclui o manifesto com as contagens copiadas, apaga o que o processo criou e marca o pipeline como concluido")

  # Conclui o manifesto do mes sem carga
  if(isSameFile){
    DuckdbOracleExecuteTemplate(
      fileTemplate = "oracle_update_DI_INGEST_MANIFEST_same_file.sql",
      tagsTemplate = list(
        tag_data_referencia = as.character(sourceZipHash$DATA_REFERENCIA),
        tag_table_name = sourceZipHash$TABLE_NAME,
        tag_last_manifest_id = as.character(lastManifest$ID_DI_INGEST_MANIFEST)
      )
    )
  }

  # Apaga a pasta extraida e o schema de trabalho; os nos seguintes, inclusive a DropWorkTables, sao dispensados
  if(isSameFile){
    DirDelete(pathExtract)
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_drop_schema.sql",
      tagsTemplate = list(
        tag_catalog = "dk",
        tag_schema = "INGESTION"
      )
    )
  }

  # Marca o pipeline como concluido quando o arquivo e igual
  ConfigSet(
    configKey = "pipeline_concluded",
    configValue = isSameFile
  )

  ## Registra o arquivo extraido no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra o arquivo extraido no log do pipeline",
    FILE_SHA256 = fileSha256,
    FILE_SIZE_BYTES = as.character(fileSizeBytes),
    SAME_FILE = isSameFile
  )

  ## Monta o manifesto da entrega com a descricao do arquivo de dados
  LoggerPipelineBlock("Monta o manifesto da entrega com a descricao do arquivo de dados")
  sourceDataFile <- sourceZipHash |>
    mutate(
      FILE_PATH = sourceDataPath,
      SOURCE_FILE = sourceZipHash$DATA_ENTRY,
      FILE_SHA256 = fileSha256,
      FILE_SIZE_BYTES = fileSizeBytes
    )

  # Retorna o manifesto da entrega com o arquivo de dados
  return(sourceDataFile)
}
####
## Fim
#
