#' @title Ler os passos do pipeline nas funções Build*
#'
#' @usage
#' ReadPipelineSteps(dirFunctions = "Funcoes")
#'
#' @description
#' Lê as fases na ordem em que a \code{\link{BuildPipeline}} as junta e, em cada
#' \code{BuildPipeline<Fase>}, os nós com a etapa e a descrição escritas antes de cada
#' nó.
#'
#' @details
#' Os nós são reconhecidos no formato do \code{tar_plan} (\code{nome = Funcao(}) e no
#' do \code{tar_target} (\code{name = nome,} seguido de \code{command = Funcao(}). A
#' etapa vem do último comentário \code{## Etapa: descrição} antes do nó, e a descrição
#' do nó, da linha \code{#} imediatamente anterior. Sem fase encontrada ou com nó sem
#' etapa declarada, a função interrompe com \code{cli_abort()}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ReadPipelineSteps, code = FALSE), "ReadPipelineSteps")`
#'
#' @param dirFunctions Texto com a pasta das funções do projeto (padrão
#'   \code{"Funcoes"}).
#'
#' @return \code{tibble} com uma linha por nó: \code{PHASE}, \code{STAGE},
#'   \code{STAGE_DESCRIPTION}, \code{STEP}, \code{STEP_FUNCTION} e
#'   \code{STEP_DESCRIPTION}.
#'
#' @seealso \code{\link{RunPipeline}}, \code{\link{BuildPipeline}}
#'
#' @references
#' targets: tar_plan (tarchetypes).
#' \url{https://docs.ropensci.org/tarchetypes/reference/tar_plan.html}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' pipelineSteps <- ReadPipelineSteps(dirFunctions = "Funcoes")
#' }
#'
#' @export
ReadPipelineSteps <- function(dirFunctions = "Funcoes"){

  ## Le as fases na ordem em que a BuildPipeline as junta

  # Linhas da funcao que junta as fases
  buildLines <- readLines(
    con  = file.path(dirFunctions, "BuildPipeline.R"),
    warn = FALSE
  )

  # Nome de cada fase chamada na BuildPipeline
  phaseNames <- str_match(buildLines, "BuildPipeline([A-Za-z]+)\\(\\)")[, 2L]

  # Descarta as linhas sem fase
  phaseNames <- phaseNames[!is.na(phaseNames)]

  # Interrompe quando nenhuma fase foi encontrada
  if(length(phaseNames) == 0L){
    cli_abort("Nenhuma fase encontrada em {.path {dirFunctions}}.", call = caller_env())
  }

  ## Le os passos de cada fase, com a etapa (##) e a descricao (#) escritas antes de cada no
  pipelineSteps <- map(
    .x = phaseNames,
    .f = function(phaseName){

      # Linhas da funcao da fase
      phaseLines <- readLines(
        con  = file.path(dirFunctions, paste0("BuildPipeline", phaseName, ".R")),
        warn = FALSE
      )

      # Etapa declarada no formato "## Etapa: descricao"; o nome da etapa pode ter espacos
      stageParts <- str_match(phaseLines, "^\\s*## ([A-Za-z]+(?: [A-Za-z]+)*): (.*)$")

      # Nome valido de objeto ou funcao
      namePattern <- "([A-Za-z][A-Za-z0-9_.]*)"

      # No no formato do tar_plan: "nome = Funcao("
      planParts <- str_match(
        string  = phaseLines,
        pattern = paste0("^\\s*", namePattern, "\\s*=\\s*", namePattern, "\\(")
      )

      # Linha seguinte, que no tar_target traz o comando
      nextLines <- c(phaseLines[-1L], "")

      # No no formato do tar_target: "name = nome," seguido de "command = Funcao("
      targetName <- str_match(phaseLines, paste0("^\\s*name\\s*=\\s*", namePattern, "\\s*,"))[, 2L]

      # Funcao do no na linha seguinte ao nome
      targetFunction <- str_match(
        string  = nextLines,
        pattern = paste0("^\\s*command\\s*=\\s*", namePattern, "\\(")
      )[, 2L]

      # Argumentos do tar_target nao sao nos
      isTargetArgument <- planParts[, 2L] %in% c("name", "command", "pattern", "cue")

      # Linhas que declaram um no no formato do tar_plan
      isPlanNode <- !is.na(planParts[, 2L]) & !isTargetArgument

      # Linhas que declaram um no no formato do tar_target
      isTargetNode <- !is.na(targetName) & !is.na(targetFunction)

      # Posicao de cada no, em qualquer dos dois formatos
      nodeLines <- which(isPlanNode | isTargetNode)

      # Linha de descricao de cada no, logo antes do no ou do tar_target
      descriptionLines <- nodeLines - 1L - isTargetNode[nodeLines]

      # Linhas que declaram uma etapa
      isStage <- !is.na(stageParts[, 2L])

      # Linha da ultima etapa antes de cada no; no sem etapa antes dele fica NA
      stageLines <- c(NA_integer_, which(isStage))[cumsum(isStage)[nodeLines] + 1L]

      # Descricao do no; vazia quando a linha anterior nao e comentario
      stepDescription <- str_match(phaseLines[descriptionLines], "^\\s*# (.*)$")[, 2L]
      stepDescription[is.na(stepDescription)] <- ""

      # Uma linha por no da fase
      phaseSteps <- tibble(
        PHASE             = phaseName,
        STAGE             = stageParts[stageLines, 2L],
        STAGE_DESCRIPTION = stageParts[stageLines, 3L],
        STEP              = fcoalesce(planParts[nodeLines, 2L], targetName[nodeLines]),
        STEP_FUNCTION     = fcoalesce(planParts[nodeLines, 3L], targetFunction[nodeLines]),
        STEP_DESCRIPTION  = stepDescription
      )

      # Retorna os passos da fase
      return(phaseSteps)
    }
  ) |>
    bind_rows()

  ## Confere a declaracao das etapas

  # Nenhum passo encontrado ou passo sem etapa declarada antes dele
  hasMissingStage <- nrow(pipelineSteps) == 0L || anyNA(pipelineSteps$STAGE)

  # Interrompe quando algum no esta sem etapa
  if(hasMissingStage){
    cli_abort("Passos sem etapa nas fases de {.path {dirFunctions}}.", call = caller_env())
  }

  # Retorna os passos de todas as fases, na ordem do pipeline
  return(pipelineSteps)
}
####
## Fim
#
