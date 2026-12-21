#' @title Carga dos pacotes e das funções do projeto
#'
#' @description
#' Carrega os pacotes do projeto sem instalar nem atualizar, resolve os nomes repetidos
#' entre pacotes e carrega as funções corporativas, as funções gerais novas e as funções
#' do projeto.
#'
#' @details
#' 1. Carrega os pacotes com `p_load(install = FALSE, update = FALSE)`.
#' 1. Define `rlang_backtrace_on_error = "full"`: erro não tratado mostra a pilha
#'     completa.
#' 1. Executa o `ResolveFunctionNameConflict.R` do `gpc.gerais`, que fixa com o
#'     `conflicted` a função preferida de cada nome repetido.
#' 1. Carrega por `tar_source()` as funções de `Funcoes`; as gerais vêm do pacote `gpc.gerais`.
#'
#' É chamado pelo `_Main.R` e pelo `Sources/_targets.R`, este com o caminho completo.
#'
#' @references
#' pacman: Package Management Tool. https://cran.r-project.org/package=pacman
#'
#' conflicted: An Alternative Conflict Resolution Strategy. https://conflicted.r-lib.org/
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Carrega os pacotes sem instalar nem atualizar
p_load(
  conflicted,
  rlang, cli, glue, magrittr,
  zip, fs, jsonlite, bit64,
  stringi, stringr,
  htmltools, bslib, reactable, processx,
  data.table, collapse,
  tibble, purrr, tidyr, dplyr, lubridate,
  DBI, ROracle, dbplyr,
  duckdb,
  snakecase, redux,
  logger, filelock,
  crew, targets, tarchetypes, voilatargets,
  gpc.gerais,
  install = FALSE,
  update = FALSE
)

# Mostra a pilha de chamadas completa no erro nao tratado
options(rlang_backtrace_on_error = "full")

# Resolve os nomes repetidos entre os pacotes carregados
source(system.file("scripts", "ResolveFunctionNameConflict.R", package = "gpc.gerais"))

# Funcoes do ingestion; as gerais vem do pacote gpc.gerais
tar_source("Funcoes")

####
## Fim
#
