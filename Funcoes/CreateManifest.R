#' @title Abrir o manifesto da entrega
#'
#' @usage
#' CreateManifest(workSchema, loadedPartition)
#'
#' @description
#' Último nó da fase Setup. Abre, ou reabre, o manifesto único da tabela no mês em
#' `DI_INGEST_MANIFEST`, na fase `STARTED`, e devolve a chave do manifesto para os nós
#' seguintes.
#'
#' @details
#' A execução vem de `ConfigGet("ingest_run_id")`. O `MERGE` de
#' `oracle_merge_DI_INGEST_MANIFEST.sql` usa a chave natural `(DATA_REFERENCIA,
#' TABLE_NAME)`: na primeira execução do mês insere a linha, e nas seguintes a reabre em
#' `STARTED`, com a origem e as contagens nulas. `ID_DI_INGEST_MANIFEST` nasce na primeira
#' execução e não muda, e é lido de volta para os nós que gravam a auditoria e o perfil.
#'
#' Quando \code{\link{CheckLoadedPartitionOracle}} encontrou a partição do mês já carregada,
#' o manifesto em `LOADED` não é reaberto: só recebe a execução corrente
#' (`oracle_update_DI_INGEST_MANIFEST_run.sql`), e a evidência da carga anterior fica
#' preservada até a \code{\link{PublishManifest}} gravar `REGISTERED`.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(CreateManifest, code = FALSE), "CreateManifest")`
#'
#' @param workSchema `tibble` devolvido por \code{\link{CreateWorkSchema}}.
#' @param loadedPartition `tibble` devolvido por \code{\link{CheckLoadedPartitionOracle}},
#'   com `LOADED_PARTITION`.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `LOAD_MODE`, `SOURCE_ZIP`, `DATA_ENTRY`, `LAYOUT_ENTRY`, `ID_DI_INGEST_RUN` e
#'   `ID_DI_INGEST_MANIFEST`.
#'
#' @seealso \code{\link{ExtractSourceDataFile}}, \code{\link{PublishManifest}},
#'   \code{\link{ReadIngestionResult}}
#'
#' @references
#' Moreau, L.; Missier, P. (Eds.) (2013). PROV-DM: The PROV Data Model. W3C
#' Recommendation. \url{https://www.w3.org/TR/prov-dm/}
#'
#' DAMA International (2017). DAMA-DMBOK: Data Management Body of Knowledge, 2. ed.,
#' cap. 8 (Data Integration and Interoperability). Technics Publications.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' ingestManifest <- CreateManifest(
#'   workSchema = workSchema,
#'   loadedPartition = loadedPartition
#' )
#' }
#'
#' @export
CreateManifest <- function(workSchema, loadedPartition){

  ## Identifica a execucao e a chave natural do manifesto
  LoggerPipelineBlock("Identifica a execucao e a chave natural do manifesto")

  # Identificador da execucao
  ingestRunId <- ConfigGet("ingest_run_id")

  # Tags comuns aos templates do manifesto
  manifestTags <- list(
    tag_data_referencia = as.character(workSchema$DATA_REFERENCIA),
    tag_table_name = workSchema$TABLE_NAME,
    tag_ingest_run_id = ingestRunId
  )

  ## Abre o manifesto em STARTED; com a particao ja carregada, so grava a execucao no manifesto LOADED
  LoggerPipelineBlock("Abre o manifesto em STARTED; com a particao ja carregada, so grava a execucao no manifesto LOADED")

  # Template padrao: abre ou reabre o manifesto do mes
  manifestTemplate <- "oracle_merge_DI_INGEST_MANIFEST.sql"

  # Particao ja carregada: preserva a fase LOADED e as contagens da carga anterior
  if(loadedPartition$LOADED_PARTITION){
    manifestTemplate <- "oracle_update_DI_INGEST_MANIFEST_run.sql"
  }

  # Grava o manifesto
  DuckdbOracleExecuteTemplate(
    fileTemplate = manifestTemplate,
    tagsTemplate = manifestTags
  )

  ## Le o identificador do manifesto, que nao muda entre as execucoes do mes
  LoggerPipelineBlock("Le o identificador do manifesto, que nao muda entre as execucoes do mes")
  manifestId <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
    filter(
      DATA_REFERENCIA == !!workSchema$DATA_REFERENCIA,
      TABLE_NAME == !!workSchema$TABLE_NAME
    ) |>
    DbPull("ID_DI_INGEST_MANIFEST")

  ## Registra o manifesto no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra o manifesto no log do pipeline",
    ID_DI_INGEST_MANIFEST = manifestId,
    TEMPLATE = manifestTemplate
  )

  ## Monta o manifesto da entrega: chave da carga, tabela, modo de carga, ZIP, arquivos e chaves
  LoggerPipelineBlock("Monta o manifesto da entrega: chave da carga, tabela, modo de carga, ZIP, arquivos e chaves")
  ingestManifest <- tibble(
    TABLE_CODE = workSchema$TABLE_CODE,
    DATA_REFERENCIA = workSchema$DATA_REFERENCIA,
    TABLE_NAME = workSchema$TABLE_NAME,
    LOAD_MODE = workSchema$LOAD_MODE,
    SOURCE_ZIP = workSchema$SOURCE_ZIP,
    DATA_ENTRY = workSchema$DATA_ENTRY,
    LAYOUT_ENTRY = workSchema$LAYOUT_ENTRY,
    ID_DI_INGEST_RUN = ingestRunId,
    ID_DI_INGEST_MANIFEST = manifestId
  )

  # Retorna o manifesto da entrega
  return(ingestManifest)
}
####
## Fim
#
