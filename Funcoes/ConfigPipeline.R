#' @title Carregar e conferir a configuração do pipeline
#'
#' @usage
#' ConfigPipeline(configFile = "Sources/config.yaml")
#'
#' @description
#' Lê o arquivo de configuração do projeto, confere chaves e valores e grava cada chave
#' no armazenamento chave-valor da configuração.
#'
#' @details
#' Etapas:
#'
#' 1. Lê o YAML por \code{\link{ReadYamlFile}}.
#' 1. Confere a presença das chaves obrigatórias (caminhos, padrões de nome do ZIP e
#'    dos arquivos, workers, leitura do TXT, perfil e relatório).
#' 1. Confere, antes da conversão, que as chaves numéricas são inteiros positivos, que
#'    `enum_max_distinct` não passa de 2048 (teto do histograma de frequência do Oracle)
#'    e que `max_rejected_pct`, quando informado, é um percentual válido.
#' 1. Converte os tipos e confere a paleta do relatório (ao menos oito cores `#RRGGBB`).
#' 1. Grava tudo com \code{\link{ConfigLoad}}.
#'
#' Qualquer chave ausente ou valor inválido interrompe com erro, sem gravar nada.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ConfigPipeline, code = FALSE), "ConfigPipeline")`
#'
#' @param configFile Texto escalar com o caminho do arquivo YAML (padrão
#'   `"Sources/config.yaml"`).
#'
#' @return `TRUE`, de forma invisível, quando a configuração foi gravada.
#'
#' @seealso \code{\link{ConfigLoad}}, \code{\link{ConfigGet}}, \code{\link{IngestCurrent}}
#'
#' @references
#' YAML Ain't Markup Language (YAML) Version 1.2.2. \url{https://yaml.org/spec/1.2.2/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' ConfigReset()
#' ConfigPipeline()
#' }
#'
#' @export
ConfigPipeline <- function(configFile = "Sources/config.yaml"){

  ## Le o arquivo de configuracao do projeto
  pipelineConfig <- ReadYamlFile(
    yamlFile = configFile
  )

  ## Confere as chaves obrigatorias

  # Chaves que devem existir no arquivo de configuracao
  requiredKeys <- c(
    "path_input",
    "path_backup",
    "path_store",
    "zip_name_regex",
    "data_file_name",
    "layout_file_name",
    "ingestion_workers",
    "read_max_line_size",
    "read_buffer_size",
    "enum_max_distinct",
    "report_palette"
  )

  # Chaves obrigatorias ausentes no arquivo
  missingKeys <- setdiff(requiredKeys, names(pipelineConfig))

  # Interrompe quando alguma chave obrigatoria esta ausente
  if(length(missingKeys) > 0L){
    cli_abort(
      "Chaves ausentes em {.file {configFile}}: {.val {missingKeys}}.",
      call = caller_env()
    )
  }

  ## Confere os valores antes da conversao de tipo

  # Chaves que devem ser inteiros positivos
  positiveIntegerKeys <- c(
    "ingestion_workers",
    "read_max_line_size",
    "read_buffer_size",
    "enum_max_distinct"
  )

  # Chaves com um unico valor no formato de inteiro positivo
  isPositiveInteger <- map_lgl(
    .x = pipelineConfig[positiveIntegerKeys],
    .f = function(keyValue) isTRUE(grepl("^[1-9][0-9]*$", keyValue))
  )

  # Interrompe quando alguma chave nao e inteiro positivo
  if(!all(isPositiveInteger)){
    cli_abort(
      "Devem ser inteiros positivos: {.field {positiveIntegerKeys[!isPositiveInteger]}}.",
      call = caller_env()
    )
  }

  # Limite de linhas rejeitadas; chave vazia ou ausente desliga a regra
  maxRejectedPct <- pipelineConfig$max_rejected_pct %||% NA

  # Limite vazio
  isEmptyLimit <- isTRUE(is.na(maxRejectedPct))

  # Limite com um unico valor numerico nao negativo
  isNumericLimit <- isTRUE(grepl("^[0-9]+([.][0-9]+)?$", maxRejectedPct))

  # Interrompe quando o limite nao e vazio nem numerico
  if(!isEmptyLimit && !isNumericLimit){
    cli_abort(
      "{.field max_rejected_pct} deve ser vazio ou um percentual numerico.",
      call = caller_env()
    )
  }

  ## Converte os valores para os tipos usados no processamento

  # Inteiros positivos ja conferidos
  pipelineConfig[positiveIntegerKeys] <- map(
    .x = pipelineConfig[positiveIntegerKeys],
    .f = as.integer
  )

  # Limite de distintos dentro do teto do histograma de frequencia do Oracle
  isEnumLimitValid <- pipelineConfig$enum_max_distinct <= 2048L

  # Interrompe quando o limite de distintos passa do teto
  if(!isEnumLimitValid){
    cli_abort(
      "{.field enum_max_distinct} deve ser no máximo 2048.",
      call = caller_env()
    )
  }

  # Limite de linhas rejeitadas ja conferido
  pipelineConfig$max_rejected_pct <- as.numeric(maxRejectedPct)

  ## Confere a paleta do relatorio

  # Paleta do relatorio, com as cores na ordem das series
  reportPalette <- pipelineConfig$report_palette

  # Paleta com ao menos oito cores
  hasEnoughColors <- length(reportPalette) >= 8L

  # Todas as cores no formato hexadecimal #RRGGBB
  isHexPalette <- all(str_detect(reportPalette, "^#[0-9A-Fa-f]{6}$"))

  # Interrompe quando a paleta e invalida
  if(!hasEnoughColors || !isHexPalette){
    cli_abort(
      "{.field report_palette} deve ter ao menos oito cores no formato #RRGGBB.",
      call = caller_env()
    )
  }

  ## Grava cada chave da configuracao conferida no armazenamento da configuracao
  ConfigLoad(pipelineConfig)

  # Retorna TRUE: configuracao gravada
  return(invisible(TRUE))
}
####
## Fim
#
