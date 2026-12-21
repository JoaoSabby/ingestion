#' @title Apagar o que a carga criou
#'
#' @usage
#' DropWorkTables(concludedManifest)
#'
#' @description
#' Nó da fase Teardown. Apaga o TXT extraído, o schema de trabalho `dk.INGESTION`, a
#' `<TABELA>_STAGE` no Oracle e as chaves `pipeline_` da configuração.
#'
#' @details
#' A pasta `<store>/extracted_txt` é removida e conferida por \code{\link{DirDelete}};
#' se continuar existindo, a função interrompe com erro. O schema é apagado com todas as
#' suas tabelas (`duckdb_drop_schema.sql`) e a `_STAGE` por `oracle_drop_table_stage.sql`;
#' os dois templates toleram objeto inexistente, como no caminho da partição já carregada.
#' Por fim, apaga as chaves `pipeline_` da configuração. Roda depois do manifesto
#' fechado (`CONCLUDED` ou `REGISTERED`), de modo que a limpeza nunca apaga dados de uma
#' carga não concluída.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(DropWorkTables, code = FALSE), "DropWorkTables")`
#'
#' @param concludedManifest `tibble` devolvido por \code{\link{PublishManifest}}, com
#'   `TABLE_NAME`.
#'
#' @return O próprio `concludedManifest`.
#'
#' @seealso \code{\link{CreateWorkSchema}}, \code{\link{CopyTableStageOracle}}
#'
#' @references
#' DuckDB 2.0 documentation: DROP statement.
#' \url{https://duckdb.org/docs/stable/sql/statements/drop}
#'
#' Oracle Database 19c SQL Language Reference: DROP TABLE.
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/sqlrf/DROP-TABLE.html}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' workTables <- DropWorkTables(concludedManifest = concludedManifest)
#' }
#'
#' @export
DropWorkTables <- function(concludedManifest){

  ## Remove a pasta dos TXT extraidos do ZIP
  LoggerPipelineBlock("Remove a pasta dos TXT extraidos do ZIP")

  # Pasta dos arquivos extraidos no store do pipeline
  pathExtract <- file.path(tar_path_store(), "extracted_txt")

  # Remove a pasta e os dois TXT; interrompe quando a pasta nao foi removida
  DirDelete(pathExtract)

  ## Remove o schema de trabalho do motor de processamento, com todas as suas tabelas
  LoggerPipelineBlock("Remove o schema de trabalho do motor de processamento, com todas as suas tabelas")
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_drop_schema.sql",
    tagsTemplate = list(
      tag_catalog = "dk",
      tag_schema = "INGESTION"
    )
  )

  ## Remove a _STAGE da tabela no Oracle
  LoggerPipelineBlock("Remove a _STAGE da tabela no Oracle")
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_drop_table_stage.sql",
    tagsTemplate = list(
      tag_table_name = concludedManifest$TABLE_NAME
    )
  )

  ## Apaga as chaves pipeline_ da configuracao
  LoggerPipelineBlock("Apaga as chaves pipeline_ da configuracao")

  # Chaves gravadas pelo pipeline
  pipelineKeys <- names(ConfigList())
  pipelineKeys <- pipelineKeys[startsWith(pipelineKeys, "pipeline_")]

  # Apaga cada chave
  walk(
    .x = pipelineKeys,
    .f = ConfigDel
  )

  # Retorna a entrega concluida
  return(concludedManifest)
}
####
## Fim
#
