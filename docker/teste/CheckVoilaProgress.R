#' @title Conferência do andamento do processo pelo Voilà
#'
#' @description
#' Define a função de teste `CheckVoilaProgress(expectedStatus)`, que confere, na API do
#' Voilà, que cada pipeline da execução corrente foi acompanhado até o estado final
#' esperado.
#'
#' @details
#' `expectedStatus` é um vetor nomeado: o nome é o código da tabela e o valor é o estado
#' final do pipeline no Voilà (`done` ou `error`). A execução e o mês vêm da configuração
#' gravada pela `IngestCurrent` (`ingest_run_id` e `data_referencia_edit`).
#'
#' A função consulta `http://127.0.0.1:8765/api/state` a cada segundo, por até 30 s, até o
#' histórico ter um retrato de cada tabela esperada. Tabela sem retrato no prazo, estado
#' diferente do esperado ou tabela a mais na execução interrompem o roteiro com mensagem.
#' Tabelas puladas pelo manifesto não rodam o pipeline e não entram em `expectedStatus`.
#'
#' @references
#' Voilà, monitor de pipelines. \url{https://github.com/JoaoSabby/voila}
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

CheckVoilaProgress <- function(expectedStatus){

  ## Identifica a execucao da IngestCurrent
  ingestRunId <- ConfigGet("ingest_run_id")

  ## Espera o retrato de cada tabela esperada no historico do Voila

  # Retratos da execucao, atualizados a cada consulta
  runHistory <- tibble()

  # Consulta a API ate o historico ter todas as tabelas ou o prazo acabar
  for(attemptNumber in seq_len(30L)){
    voilaState <- fromJSON("http://127.0.0.1:8765/api/state")
    runHistory <- as_tibble(voilaState$history) |>
      filter(run == ingestRunId)
    if(all(names(expectedStatus) %in% runHistory$pipeline)){
      break
    }
    Sys.sleep(1)
  }

  ## Compara o estado final de cada pipeline com o esperado

  # Estado de cada tabela esperada, NA quando nao ha retrato
  voilaStatus <- runHistory$status[match(names(expectedStatus), runHistory$pipeline)]

  # Tabelas da execucao que nao estavam previstas
  extraPipelines <- setdiff(runHistory$pipeline, names(expectedStatus))

  # Interrompe o roteiro quando algum estado diverge
  if(!identical(voilaStatus, unname(expectedStatus)) || length(extraPipelines) > 0L){
    stop(
      paste0(
        "Voilà: esperado ", paste(names(expectedStatus), expectedStatus, sep = "=", collapse = ", "),
        "; encontrado ", paste(runHistory$pipeline, runHistory$status, sep = "=", collapse = ", "),
        " na execução ", ingestRunId, "."
      ),
      call. = FALSE
    )
  }
  message(
    "[OK] Voilà acompanhou ", paste(names(expectedStatus), expectedStatus, sep = "=", collapse = ", ")
  )

  invisible(runHistory)
}
####
## Fim
#
