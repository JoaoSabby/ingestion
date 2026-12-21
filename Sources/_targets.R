#' @title Script do pipeline targets de uma tabela em um mês
#'
#' @description
#' Define as opções do `targets` e o pipeline de uma tabela em um mês, montado pela
#' `BuildPipeline()`, executado pela `RunPipeline()` no store próprio da tabela e mês.
#'
#' @details
#' Opções definidas em `tar_option_set()`:
#'
#' 1. todos os pacotes carregados, nos workers;
#' 1. resultados em parquet com `zstd` nível 7;
#' 1. parada no primeiro erro: a tabela falha e é reprocessada na próxima execução;
#' 1. workspace do nó que falhou gravado em `<store>/workspaces`, aberto por
#'     `tar_workspace()` e `tar_traceback()`;
#' 1. memória transitória, coleta de lixo a cada nó, e dados lidos e gravados pelos
#'     próprios workers;
#' 1. paralelismo pelo `crew` entre os nós independentes, com `ingestion_workers` workers
#'     do `config.yaml` e um worker de reserva, com o log de cada worker (saídas do
#'     processo) em `<store>/logger/crew`, e a telemetria de CPU e memória de cada worker
#'     em `<store>/telemetry`, lida pelo agente do Voilà.
#'
#' Antes das opções, guarda `mainProcessId`, o PID da sessão principal do `tar_make`,
#' levado aos workers como global para o logger separar os registros dos workers
#' (`WORKER`) e para a `LoggerPipelineError` saber quando há log do crew.
#'
#' O script é chamado pela `tar_make()` com o caminho completo
#' `/soft/bdq/link/ufrgs/gpc.ingestion/Sources/_targets.R`.
#'
#' @references
#' Landau, W. M. (2021). The targets R package. Journal of Open Source Software, 6(57),
#' 2959. https://doi.org/10.21105/joss.02959
#'
#' crew: A Distributed Worker Launcher Framework. https://wlandau.github.io/crew/
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Pacotes e funcoes do projeto
library(targets)
tar_source("/soft/bdq/link/ufrgs/gpc.ingestion/_Setup.R")

# PID da sessao principal do tar_make; vai aos workers como global, para o logger separar
# os registros dos workers e os da sessao principal
mainProcessId <- Sys.getpid()

# Pasta dos logs do crew no store, um arquivo por worker com as saidas do processo
pathCrewLog <- file.path(tar_path_store(), "logger", "crew")

# Pasta da telemetria no store: um arquivo do autometric por worker, com o no em
# execucao em cada amostra, lido pelo agente do Voila
pathTelemetry <- file.path(tar_path_store(), "telemetry")

# Opcoes do targets: todos os pacotes carregados nos workers; resultados em
# parquet com zstd; parada no primeiro erro (a tabela falha e e reprocessada na proxima
# execucao); dados lidos e gravados pelos proprios workers; paralelismo pelo crew entre os nos
# independentes ate o limite do config.yaml, com um worker de reserva
tar_option_set(
  packages = p_loaded(),
  library = "/opt/hpc/R/library-latest",
  format = "parquet",
  error = "stop",
  workspace_on_error = TRUE,
  memory = "transient",
  garbage_collection = 1L,
  resources = tar_resources(
    parquet = tar_resources_parquet(
      compression = "zstd",
      compression_level = 7L
    )
  ),
  storage = "worker",
  retrieval = "worker",
  controller = crew_controller_local(
    name = "ingestion",
    workers = ConfigGet("ingestion_workers"),
    seconds_idle = 30L,
    reset_globals = FALSE,
    options_local = crew_options_local(log_directory = pathCrewLog),
    options_metrics = crew_options_metrics(
      path = pathTelemetry,
      seconds_interval = 1L
    ),
    backup = crew_controller_local(
      name = "ingestion_backup",
      workers = 1L,
      options_local = crew_options_local(log_directory = pathCrewLog),
      options_metrics = crew_options_metrics(
        path = pathTelemetry,
        seconds_interval = 1L
      )
    )
  )
)

# Pipeline de uma tabela em um mes, com store proprio
BuildPipeline()

####
## Fim
#
