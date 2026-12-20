#' @title Registrar no log o erro de um nó do pipeline
#'
#' @usage
#' LoggerPipelineError(nodeCommand)
#'
#' @description
#' Avalia o comando do nó e, se ele falhar, grava no log do pipeline um registro
#' \code{ERROR} com a função do nó (\code{OPERATION}) e a mensagem completa do erro
#' (\code{ERROR_MESSAGE}), o log do crew do worker (\code{CREW_LOG}) e a pilha de
#' chamadas (\code{STACK}), repassando o erro ao \code{targets} com o original como causa.
#'
#' @details
#' O comando é avaliado por \code{try_fetch()}, cujo tratador roda antes de a pilha ser
#' desfeita; assim \code{\link{ReadCallStack}} ainda lê cada função do projeto com o
#' arquivo, a linha e os parâmetros no momento do erro.
#'
#' O log do crew é a saída padrão do worker, lida por
#' \code{Sys.readlink("/proc/self/fd/1")}. Só existe no worker: o registro feito na sessão
#' principal do \code{tar_make} (PID igual a \code{mainProcessId}, guardado no
#' \code{_targets.R}) grava \code{CREW_LOG} vazio.
#'
#' O erro não é tratado: depois do registro, é relançado por \code{cli_abort()} com a
#' função do nó, o log do crew (no worker) e \code{parent} igual ao erro original, cuja
#' mensagem continua inteira como causa. Uma falha na gravação do registro emite aviso
#' por \code{cli_warn()}, para não encobrir o erro do nó. É chamada pela
#' \code{\link{HookOuterOperation}}; as funções do pipeline não usam
#' \code{log_error()}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(LoggerPipelineError, code = FALSE), "LoggerPipelineError")`
#'
#' @param nodeCommand Comando do nó, avaliado dentro da função (avaliação tardia do
#'   argumento).
#'
#' @return O valor devolvido pelo comando do nó.
#'
#' @seealso \code{\link{HookOuterOperation}}, \code{\link{ReadCallStack}},
#'   \code{\link{LoggerPipelineBlock}}
#'
#' @references
#' logger: A Lightweight, Modern and Flexible Logging Utility.
#' \url{https://daroczig.github.io/logger/}
#'
#' Wickham, H. (2019). Advanced R, 2nd ed., cap. 8 (Conditions). Chapman and Hall/CRC.
#' \url{https://adv-r.hadley.nz/conditions.html}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' nodeResult <- LoggerPipelineError(LoadSourceData(...))
#' }
#'
#' @export
LoggerPipelineError <- function(nodeCommand){

  ## Identifica a chamada da funcao do no, para o log registrar o passo que falhou
  LoggerPipelineBlock(
    "Identifica a chamada da funcao do no, para o log registrar o passo que falhou"
  )
  nodeCall <- substitute(nodeCommand)

  ## Avalia o comando do no e registra no log o erro que o interromper, sem trata-lo
  LoggerPipelineBlock(
    "Avalia o comando do no e registra no log o erro que o interromper, sem trata-lo"
  )
  nodeResult <- try_fetch(
    expr = nodeCommand,
    error = function(nodeError){

      # Funcao do no que falhou
      operationName <- deparse1(nodeCall[[1L]])

      # Log do crew do worker: a saida padrao do worker e o arquivo do log; vazio na sessao
      # principal do tar_make, identificada pelo PID guardado no _targets.R
      crewLog <- ""
      if(Sys.getpid() != mainProcessId){
        crewLog <- Sys.readlink("/proc/self/fd/1")
      }

      # Registra o erro com a funcao do no, a mensagem completa, inclusive a causa, o log do
      # crew e a pilha de chamadas lida antes de o erro desfaze-la; uma falha na gravacao
      # avisa, para nao encobrir o erro do no
      tryCatch(
        expr = log_error(
          OPERATION = operationName,
          ERROR_MESSAGE = conditionMessage(nodeError),
          CREW_LOG = crewLog,
          STACK = ReadCallStack()
        ),
        error = function(loggerError){
          cli_warn("Falha ao gravar o erro do nó no log: {conditionMessage(loggerError)}")
        }
      )

      # Mensagem do erro repassado: a funcao do no e, no worker, o log do crew
      errorMessage <- "Falha no nó {.fn {operationName}}."
      if(nzchar(crewLog)){
        errorMessage <- c(errorMessage, "i" = "Log do crew: {.path {crewLog}}")
      }

      # Repassa o erro ao targets, com o erro original como causa
      cli_abort(
        message = errorMessage,
        parent = nodeError,
        call = NULL
      )
    }
  )

  # Retorna o valor devolvido pelo comando do no
  return(nodeResult)
}
####
## Fim
#
