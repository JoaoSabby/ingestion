#' @title Configurar o logger do pipeline no processo do nó
#'
#' @usage
#' LoggerPipelineStart()
#'
#' @description
#' Configura o logger do processo que executa o nó: nível \code{INFO}, uma linha JSON
#' por registro (JSON Lines) no arquivo \code{<store>/logger/pipeline.log} e, em todo
#' registro, o processo, a sessão (worker ou principal), a fase e a etapa do nó.
#'
#' @details
#' O layout grava primeiro \code{LOG_TIME}, \code{LOG_LEVEL} e \code{PROCESS_ID}. A
#' fase (\code{PHASE}) e a etapa (\code{STAGE}) são lidas dos arquivos
#' \code{BuildPipeline<Fase>.R} da pasta \code{Funcoes} do projeto do
#' \code{_targets.R}: a fase vem do nome do arquivo, e a etapa, do último comentário
#' \code{## <Etapa>:} antes da linha \code{<nó> = Funcao(}. O processo (\code{PROCESS})
#' vem de \code{ConfigGet("ingest_process")}, gravado pela task. \code{WORKER} é
#' \code{TRUE} quando o PID do processo difere de \code{mainProcessId}, o PID da sessão
#' principal do \code{tar_make} guardado no \code{_targets.R} e levado aos workers como
#' global. Esses campos são
#' fixados no \code{log_formatter()} em volta de \code{formatter_json()}. A pasta
#' \code{logger} é criada pela \code{\link{RunPipeline}}. Cada gravação pega a trava
#' exclusiva do arquivo \code{pipeline.log.lock} (pacote \code{filelock}), para que dois
#' workers do crew não emendem registros na mesma linha.
#'
#' Por fim, liga o profiling do DuckDB na conexão do processo
#' (\code{duckdb_set_profiling_client.sql}) e nas sessões dos servidores Quack dos
#' catálogos \code{dk} e \code{im} (\code{duckdb_set_profiling_server.sql}). Cada perfil
#' vai para \code{<store>/logger/profiling_<PID>_<cliente|dk|im>.json}, com caminho
#' absoluto porque o servidor grava o seu; os caminhos ficam na opção
#' \code{gi.profiling_files}, lida pela \code{\link{LoggerPipelineProfile}}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(LoggerPipelineStart, code = FALSE), "LoggerPipelineStart")`
#'
#' @return \code{invisible(TRUE)} ao concluir a configuração.
#'
#' @seealso \code{\link{LoggerPipelineBlock}}, \code{\link{LoggerPipelineQuery}},
#'   \code{\link{HookBeforeOperation}}
#'
#' @references
#' logger: A Lightweight, Modern and Flexible Logging Utility.
#' \url{https://daroczig.github.io/logger/}
#'
#' JSON Lines. \url{https://jsonlines.org/}
#'
#' Bray, T. (2017). RFC 8259: The JavaScript Object Notation (JSON) Data Interchange
#' Format. \url{https://www.rfc-editor.org/rfc/rfc8259}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' LoggerPipelineStart()
#' }
#'
#' @export
LoggerPipelineStart <- function(){

  ## Configura o nivel, o layout e o arquivo do log

  # Registra a partir do nivel INFO
  log_threshold(INFO)

  # Uma linha JSON por registro, com instante, nivel e processo antes dos campos
  log_layout(layout_json_parser(
    fields = c(
      LOG_TIME = "time",
      LOG_LEVEL = "level",
      PROCESS_ID = "pid"
    )
  ))

  # Arquivo do log na pasta logger do store, criada pela RunPipeline
  logFile <- file.path(tar_path_store(), "logger", "pipeline.log")

  # Grava cada registro com a trava do arquivo, para que dois workers nao emendem linhas
  log_appender(function(lines){

    # Trava exclusiva, solta ao fim da gravacao
    logLock <- lock(paste0(logFile, ".lock"))
    on.exit(unlock(logLock), add = TRUE)

    # Acrescenta os registros ao fim do arquivo
    cat(
      lines,
      file = logFile,
      append = TRUE,
      sep = "\n"
    )

    # Retorna ao concluir a gravacao
    return(invisible(TRUE))
  })

  ## Localiza o no em execucao no plano do pipeline

  # Pasta do projeto: a do _targets.R, ou a de cima quando o script fica em Sources
  projectPath <- dirname(tar_path_script())
  if(basename(projectPath) == "Sources"){
    projectPath <- dirname(projectPath)
  }

  # Arquivos das fases do pipeline, um por fase, na pasta Funcoes do projeto do _targets.R
  phaseFiles <- list.files(
    path = file.path(projectPath, "Funcoes"),
    pattern = "^BuildPipeline[A-Z][A-Za-z]*[.]R$",
    full.names = TRUE
  )

  # Linhas de cada fase, com a fase tirada do nome do arquivo e a etapa do ultimo
  # comentario "## <Etapa>:" anterior a linha
  phaseLines <- map(
    .x = phaseFiles,
    .f = function(phaseFile){

      # Linhas da fase, com a fase tirada do nome do arquivo e a etapa do ultimo "## <Etapa>:"
      phaseFileLines <- tibble(
        PHASE = str_remove_all(
          string = basename(phaseFile),
          pattern = "^BuildPipeline|[.]R$"
        ),
        LINE_TEXT = readLines(
          con = phaseFile,
          warn = FALSE
        )
      ) |>
        mutate(
          STAGE = str_match(
            string = LINE_TEXT,
            pattern = "^\\s*## ([A-Za-z ]+):"
          )[, 2L]
        ) |>
        fill(STAGE)

      # Retorna as linhas da fase
      return(phaseFileLines)
    }
  ) |>
    list_rbind()

  # Padrao da linha do no em execucao, no formato "nome = Funcao("
  nodePattern <- paste0("^\\s*", tar_name(), " = [A-Za-z_][A-Za-z0-9_]*[(]")

  # Linha do no em execucao
  nodeLine <- phaseLines |>
    filter(
      str_detect(
        string = LINE_TEXT,
        pattern = nodePattern
      )
    ) |>
    slice_head(n = 1L)

  ## Inclui em todo registro o processo, a sessao, a fase e a etapa do no

  # Processo que chamou o pipeline, gravado pela task
  pipelineProcess <- ConfigGet("ingest_process")

  # Registro feito por worker do crew: PID diferente do da sessao principal do tar_make,
  # guardado no _targets.R
  isWorker <- (Sys.getpid() != mainProcessId)

  # Campos do contexto antes dos campos de cada registro
  log_formatter(function(..., .logcall = sys.call(), .topcall = sys.call(-1),
                         .topenv = parent.frame()){
    formatter_json(
      PROCESS = pipelineProcess,
      WORKER = isWorker,
      PHASE = nodeLine$PHASE,
      STAGE = nodeLine$STAGE,
      ...,
      .logcall = .logcall,
      .topcall = .topcall,
      .topenv = .topenv
    )
  })

  ## Habilita o profiling do cliente e das sessoes dos servidores Quack

  # Arquivos dos perfis do processo, com caminho absoluto porque o servidor grava o seu
  profilingFiles <- file.path(
    normalizePath(file.path(tar_path_store(), "logger")),
    paste0("profiling_", Sys.getpid(), "_", c("cliente", "dk", "im"), ".json")
  )
  names(profilingFiles) <- c("cliente", "dk", "im")

  # Guarda os caminhos para a LoggerPipelineProfile
  options(gi.profiling_files = profilingFiles)

  # Profiling da conexao do processo
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_set_profiling_client.sql",
    tagsTemplate = list(tag_profiling_file = profilingFiles[["cliente"]]),
    logger = FALSE
  )

  # Profiling das sessoes dos servidores Quack dos catalogos dk e im
  walk(
    .x = c("dk", "im"),
    .f = function(quackCatalog){
      DuckdbExecuteTemplate(
        fileTemplate = "duckdb_set_profiling_server.sql",
        tagsTemplate = list(
          tag_quack_catalog = quackCatalog,
          tag_profiling_file = profilingFiles[[quackCatalog]]
        ),
        logger = FALSE
      )
    }
  )

  # Retorna ao concluir a configuracao
  return(invisible(TRUE))
}
####
## Fim
#
