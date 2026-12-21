#' @title Gerar o Ingestion Report da tabela no mês
#'
#' @usage
#' RenderIngestionReport(workTables)
#'
#' @description
#' Nó da fase Teardown, o último do pipeline: gera o Ingestion Report da tabela no mês, em
#' HTML autocontido, com as abas Manifesto e Audit.
#'
#' @details
#' Roda depois de \code{\link{DropWorkTables}}, com o manifesto já fechado
#' (`CONCLUDED` ou `REGISTERED`). O documento
#' `Sources/ingestion_report/ingestion_report.qmd` recebe a chave do manifesto
#' (`DATA_REFERENCIA` e `TABLE_NAME`) e a pasta do store da unidade, de onde lê o layout
#' (`sourceLayout`) e a estrutura da tabela de destino (`tableStructure`).
#'
#' O relatório vai para `<store>/report/ingestion_report.html`. A falha da renderização
#' vira aviso e não reprova a entrega, já fechada.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(RenderIngestionReport, code = FALSE), "RenderIngestionReport")`
#'
#' @param workTables `tibble` devolvido por \code{\link{DropWorkTables}}, com
#'   `DATA_REFERENCIA` e `TABLE_NAME`.
#'
#' @return `workTables` com a coluna `REPORT_FILE`, o caminho do relatório, ou `NA` quando
#'   ele não foi gerado.
#'
#' @seealso \code{\link{RenderQuartoPanel}}, \code{\link{ReadAuditFindings}}
#'
#' @references
#' Quarto: Dashboards.
#' \url{https://quarto.org/docs/dashboards/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' ingestionReport <- RenderIngestionReport(workTables = workTables)
#' }
#'
#' @export
RenderIngestionReport <- function(workTables){

  ## Define o documento e o arquivo do relatorio
  LoggerPipelineBlock("Define o documento e o arquivo do relatorio")

  # Documento Quarto do relatorio, na pasta Sources do projeto
  qmdFile <- file.path(
    dirname(tar_path_script()),
    "ingestion_report",
    "ingestion_report.qmd"
  )

  # Relatorio no store da unidade
  reportFile <- file.path(
    tar_path_store(),
    "report",
    "ingestion_report.html"
  )

  # Mes de referencia em texto (AAAA-MM-DD)
  monthText <- as.character(workTables$DATA_REFERENCIA)

  ## Gera o relatorio; a falha vira aviso e nao reprova a entrega, ja fechada
  LoggerPipelineBlock("Gera o relatorio; a falha vira aviso e nao reprova a entrega, ja fechada")
  reportFile <- tryCatch(
    expr = {

      # Renderiza o documento do relatorio
      RenderQuartoPanel(
        qmdFile = qmdFile,
        panelFile = reportFile,
        panelParams = list(
          data_referencia = monthText,
          table_name = workTables$TABLE_NAME,
          store_path = tar_path_store()
        ),
        panelTitle = paste0(workTables$TABLE_NAME, " · ", str_sub(monthText, 1L, 7L))
      )

      # Caminho do relatorio gerado
      reportFile
    },
    error = function(reportError){

      # Mensagem do erro
      errorMessage <- conditionMessage(reportError)

      # Avisa sem reprovar a entrega
      cli_warn("O Ingestion Report não foi gerado: {errorMessage}")

      # Retorna ausente
      return(NA_character_)
    }
  )

  ## Acrescenta o caminho do relatorio a entrega, ausente sem relatorio
  LoggerPipelineBlock("Acrescenta o caminho do relatorio a entrega, ausente sem relatorio")
  ingestionReport <- workTables |>
    mutate(REPORT_FILE = reportFile)

  # Retorna a entrega com o caminho do relatorio
  return(ingestionReport)
}
####
## Fim
#
