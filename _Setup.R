#' @title Inicialização do ambiente do projeto
#'
#' @description
#' Prepara a sessão R do gpc.ingestion: bibliotecas, variáveis de ambiente, pacotes,
#' funções do `gpc.gerais` e do projeto, metadados do banco e mensagem de início.
#'
#' @details
#' 1. Fixa as bibliotecas de pacotes: `R_LIBS_USER` em `/dev/null` e `R_LIBS_SITE` em
#'     `/opt/hpc/R/library-latest`, no início do caminho de busca, com
#'     `R_MAKEVARS_LEVEL = "001"`.
#' 1. Define `rlang_backtrace_on_error = "full"`: erro não tratado mostra a pilha
#'     completa.
#' 1. Aponta `R_VALKEY_STORE` para o socket do Valkey do projeto e libera memória.
#' 1. Executa o `ConfigRstudio.R` do `gpc.gerais` e lê os parâmetros do sistema em
#'     `parSys`.
#' 1. Carrega o `pacman`, a biblioteca nativa do `duckdb` quando ainda não carregada e
#'     os demais pacotes com `p_load(install = FALSE, update = FALSE)`.
#' 1. Executa o `ResolveFunctionNameConflict.R` do `gpc.gerais`, que fixa com o
#'     `conflicted` a função preferida de cada nome repetido.
#' 1. Carrega as funções do `gpc.gerais` e do `gpc.ingestion` pela
#'     `SourceFuncoesProjeto()`.
#' 1. Carrega os metadados do banco (`MetadadosDatabase`), quando o arquivo existe.
#' 1. No servidor `ludu`, executa a `BackupSetup()`.
#' 1. Fixa a semente aleatória em `42L`.
#' 1. Em sessão interativa, limpa o console e mostra a versão do R e a mensagem de
#'     ambiente inicializado.
#'
#' É chamado pelo `_Main.R` e pelo `Sources/_targets.R`, este com o caminho completo.
#'
#' @references
#' pacman: Package Management Tool. https://cran.r-project.org/package=pacman
#'
#' conflicted: An Alternative Conflict Resolution Strategy. https://conflicted.r-lib.org/
#'
#' crayon: Colored Terminal Output. https://cran.r-project.org/package=crayon
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}










#### Inicializacoes Gerais ####

Sys.setenv(R_LIBS_USER = "/dev/null")
Sys.setenv(R_LIBS_SITE = "/opt/hpc/R/library-latest")
Sys.setenv(R_MAKEVARS_LEVEL = "001")

# Mostra a pilha de chamadas completa no erro nao tratado
options(rlang_backtrace_on_error = "full")

# Biblioteca corporativa de pacotes no inicio do caminho de busca
invisible(.libPaths(Sys.getenv("R_LIBS_SITE")))

# Valkey database
Sys.setenv(R_VALKEY_STORE = "/soft/bdq/data/ufrgs/gpc.ingestion/Cache/valkey/run/valkey.sock")

# Libera memoria
invisible(gc(full = TRUE, reset = TRUE, verbose = FALSE))

# Configuracoes do RStudio
source("/soft/bdq/link/ufrgs/gpc.gerais/Sources/ConfigRstudio.R")

# Parametro do sistema
parSys <- getOption("parSys")

# Biblioteca basica
library(pacman, warn.conflicts = FALSE, quietly = TRUE, verbose = FALSE)

# Se nao carregou a do duckdb
if(!isNamespaceLoaded("duckdb")){
  dyn.load(system.file("libs/duckdb.so", package = "duckdb"), local = FALSE)
  p_load(duckdb)
}

# Bibliotecas
p_load(
  conflicted,
  rlang, cli, glue, crayon, magrittr,
  digest, zip, fs, jsonlite, bit64, tibbleprint,
  stringi, stringr,
  htmltools, bslib, reactable, echarts4r, processx,
  data.table, collapse,
  tibble, purrr, tidyr, dplyr, lubridate,
  DBI, ROracle, dbplyr,
  duckdb,
  snakecase, redux,
  logger, autometric,
  crew, targets, tarchetypes, voilatargets,
  install = FALSE,
  update = FALSE
)

# Resolucao de conflitos entre nomes de funcoes
sys.source("/soft/bdq/link/ufrgs/gpc.gerais/Sources/ResolveFunctionNameConflict.R")

#### Carrega funcoes ####
source("/soft/bdq/link/ufrgs/gpc.gerais/Funcoes/SourceFuncoesProjeto.R")
suppressMessages(SourceFuncoesProjeto("gpc.gerais", compilar = FALSE))
suppressMessages(SourceFuncoesProjeto("gpc.ingestion", compilar = FALSE))

# Arquivo de Metadados
arquivoMetadadoDatabase <- ArquivoRdata(
  projeto = "gpc.gerais",
  arquivo = "MetadadosDatabase"
)

# Se existe metadadosDatabase
if(file.exists(arquivoMetadadoDatabase)){
  # Carrega metadados Database
  load(arquivoMetadadoDatabase)
}

# Se em ambiente de desenvolvimento
if(parSys$NomeServidor == "ludu"){
  BackupSetup()
}

# Fixa o Random Number Generation
# RNGkind("L'Ecuyer-CMRG")
# set.seed(42L, "L'Ecuyer-CMRG")
set.seed(42L)

if(interactive()){

  # Se esta no console do RStudio
  if(rstudioapi::isAvailable()){
    cat("\f")
  } else {
    system("clear")
  }

  # Mensagem de inicializacao
  cor1_bg <- "#3D059B"
  cor1_bg <- "#FF5C00"
  cor1_fg <- "#E2E8F0"
  cor1_fg <- "#0F0F00"

  cor2_bg <- "#40E0FF"
  cor2_fg <- "#0F0F00"

  seg1 <- combine_styles(
    make_style(cor1_fg),
    make_style(cor1_bg, bg = TRUE),
    bold
  )

  transicao_1_2 <- combine_styles(
    make_style(cor1_bg),
    make_style(cor2_bg, bg = TRUE)
  )

  seg2 <- combine_styles(
    make_style(cor2_fg),
    make_style(cor2_bg, bg = TRUE),
    bold
  )

  ponta_inicio <- make_style(cor1_bg)
  ponta_final  <- make_style(cor2_bg)

  ambiente <- paste0(R.version.string)

  cat(
    ponta_inicio("\uE0B6"),
    seg1(paste0(" ", ambiente, "  ")),
    transicao_1_2("\uE0B0"),
    seg2(" Ambiente inicializado "),
    ponta_final("\uE0B0"),
    "\n\n",
    sep = ""
  )

}



####
## Fim
#
