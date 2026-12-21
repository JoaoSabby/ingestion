#' @title Fechar o manifesto da entrega
#'
#' @usage
#' PublishManifest(profileColumn, loadedPartition)
#'
#' @description
#' Nó da fase Teardown. Fecha o manifesto da tabela no mês depois do selo, das estatísticas
#' e do perfil: `CONCLUDED` na carga normal ou `REGISTERED` quando a partição já estava no
#' Oracle, e confere a fase gravada.
#'
#' @details
#' | Caminho | Template | Fase |
#' |---|---|---|
#' | carga normal | `oracle_update_DI_INGEST_MANIFEST_concluded.sql` | `LOADED` > `CONCLUDED` |
#' | partição já carregada | `oracle_update_DI_INGEST_MANIFEST_registered.sql` | `LOADED` > `REGISTERED` |
#'
#' Em `REGISTERED` só `LOADED_ROW_COUNT` fica preenchida, com as linhas da partição
#' contadas pela \code{\link{CheckLoadedPartitionOracle}}. As duas fases são finais: a
#' \code{\link{IngestCurrent}} não manda de novo a tabela no mês.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(PublishManifest, code = FALSE), "PublishManifest")`
#'
#' @param profileColumn `tibble` devolvido por \code{\link{PublishProfile}}, com a chave
#'   da carga, a execução e o manifesto.
#' @param loadedPartition `tibble` devolvido por \code{\link{CheckLoadedPartitionOracle}},
#'   com `LOADED_PARTITION` e `PARTITION_ROW_COUNT`.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `ID_DI_INGEST_RUN`, `ID_DI_INGEST_MANIFEST` e `INGEST_PHASE`.
#'
#' @seealso \code{\link{CreateManifest}}, \code{\link{PublishProfile}},
#'   \code{\link{CheckLoadedPartitionOracle}}
#'
#' @references
#' Moreau, L.; Missier, P. (Eds.) (2013). PROV-DM: The PROV Data Model. W3C
#' Recommendation. \url{https://www.w3.org/TR/prov-dm/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' concludedManifest <- PublishManifest(
#'   profileColumn = profileColumn,
#'   loadedPartition = loadedPartition
#' )
#' }
#'
#' @export
PublishManifest <- function(profileColumn, loadedPartition){

  ## Escolhe a fase final: CONCLUDED na carga normal, REGISTERED na particao ja carregada
  LoggerPipelineBlock("Escolhe a fase final: CONCLUDED na carga normal, REGISTERED na particao ja carregada")

  # Fase final da carga normal
  ingestPhase <- "CONCLUDED"

  # Tags comuns aos dois templates
  manifestTags <- list(
    tag_data_referencia = as.character(profileColumn$DATA_REFERENCIA),
    tag_table_name = profileColumn$TABLE_NAME
  )

  # Particao ja carregada: fase REGISTERED com as linhas da particao
  if(loadedPartition$LOADED_PARTITION){
    ingestPhase <- "REGISTERED"
    manifestTags$tag_loaded_row_count <- as.character(loadedPartition$PARTITION_ROW_COUNT)
  }

  ## Grava a fase final no manifesto
  LoggerPipelineBlock("Grava a fase final no manifesto")
  DuckdbOracleExecuteTemplate(
    fileTemplate = paste0("oracle_update_DI_INGEST_MANIFEST_", tolower(ingestPhase), ".sql"),
    tagsTemplate = manifestTags
  )

  ## Confere a fase gravada
  LoggerPipelineBlock("Confere a fase gravada")

  # Fase gravada no manifesto da tabela no mes
  savedPhase <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
    filter(
      DATA_REFERENCIA == !!profileColumn$DATA_REFERENCIA,
      TABLE_NAME == !!profileColumn$TABLE_NAME
    ) |>
    DbPull("INGEST_PHASE")

  # Manifesto na fase final esperada
  isClosed <- identical(savedPhase, ingestPhase)

  # Interrompe quando o manifesto nao saiu de LOADED
  if(!isClosed){
    cli_abort("Manifesto {profileColumn$ID_DI_INGEST_MANIFEST} não passou para {ingestPhase}.")
  }

  ## Registra o fechamento no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra o fechamento no log do pipeline",
    TABLE_NAME = profileColumn$TABLE_NAME,
    ID_DI_INGEST_MANIFEST = profileColumn$ID_DI_INGEST_MANIFEST,
    INGEST_PHASE = ingestPhase
  )

  ## Monta o manifesto fechado: chave da carga, execucao, manifesto e fase
  LoggerPipelineBlock("Monta o manifesto fechado: chave da carga, execucao, manifesto e fase")
  concludedManifest <- profileColumn |>
    select(
      TABLE_CODE,
      DATA_REFERENCIA,
      TABLE_NAME,
      ID_DI_INGEST_RUN,
      ID_DI_INGEST_MANIFEST
    ) |>
    mutate(INGEST_PHASE = ingestPhase)

  # Retorna o manifesto fechado
  return(concludedManifest)
}
####
## Fim
#
