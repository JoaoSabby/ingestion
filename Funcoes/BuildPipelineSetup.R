#' @title Montar os targets da fase Setup
#'
#' @usage
#' BuildPipelineSetup()
#'
#' @description
#' Monta, com `tar_plan()`, os nós da fase Setup do pipeline de uma tabela em um mês.
#'
#' @details
#' Abre a carga da tabela no mês: confere o ZIP, a tabela de destino e a partição já
#' carregada, cria o schema de trabalho e abre o manifesto. Nós: `sourceZip`,
#' `targetTable`, `loadedPartition`, `workSchema` e `ingestManifest`.
#'
#' A função não tem lógica: cada nó é escrito como `nome = Funcao(argumento = target)`,
#' e os comentários `## <Etapa>: <descricao>` dão a etapa lida pela
#' \code{\link{ReadPipelineSteps}}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(BuildPipelineSetup, code = FALSE), "BuildPipelineSetup")`
#'
#' @return Lista de objetos de target da fase, consumida por \code{\link{BuildPipeline}}.
#'
#' @seealso \code{\link{BuildPipeline}}, \code{\link[tarchetypes]{tar_plan}}
#'
#' @references
#' The targets R Package User Manual. \url{https://books.ropensci.org/targets/}
#'
#' tarchetypes: Archetypes for Targets. \url{https://docs.ropensci.org/tarchetypes/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' BuildPipelineSetup()
#' }
#'
#' @export
BuildPipelineSetup <- function(){

  ## Monta os targets da fase Setup
  pipelineSetup <- tar_plan(

    ## Checking: ZIP, tabela de destino e particao ja carregada

    # Confere o ZIP da tabela no mes, com o TXT e o layout
    sourceZip = CheckSourceZip(),
    # Confere a tabela de destino no Oracle
    targetTable = CheckTableOracle(
      sourceZip = sourceZip
    ),
    # Confere se o mes ja foi carregado por execucao anterior e marca os nos a dispensar
    loadedPartition = CheckLoadedPartitionOracle(
      targetTable = targetTable
    ),

    ## Opening: schema de trabalho e manifesto da tabela no mes

    # Cria o schema de trabalho dk.INGESTION
    workSchema = CreateWorkSchema(
      sourceZip = sourceZip,
      targetTable = targetTable
    ),
    # Abre o manifesto da tabela no mes em STARTED, ou mantem LOADED na particao ja carregada
    ingestManifest = CreateManifest(
      workSchema = workSchema,
      loadedPartition = loadedPartition
    )
  )

  # Retorna a lista de targets da fase Setup para o BuildPipeline
  return(pipelineSetup)
}
####
## Fim
#
