#' @title Inicialização do contêiner de processamento de teste
#'
#' @description
#' Inicia os servidores Quack de teste (`qk` e `im`) com `quack_server/duckdb_server_startup.sh`,
#' o mesmo script do servidor de processamento, confere que as portas respondem e mantém o
#' contêiner ativo.
#'
#' @details
#' Ponto de entrada da imagem de `docker/Dockerfile`. O compose monta
#' `duckdb_server_startup.sh` e `duckdb_server_startup.sql` em `/opt/hpc/scripts/duckdb`,
#' onde a imagem já tem o `duckdb_config.sh` de teste.
#'
#' 1. Grava o token de `QUACK_SERVER_TOKEN` em `/opt/hpc/oracle/secrets.env`, arquivo
#'    lido pelo startup como `DUCKDB_QUACK_TOKEN`.
#' 1. Cria as pastas da base nativa (`qk`) e dos temporários, que no servidor já existem.
#' 1. Executa `duckdb_server_startup.sh` e espera até 60 s que as portas 9494 e 9696
#'    aceitem conexão; sem resposta, mostra os logs e encerra com erro.
#' 1. Inicia o Voilà (`voila start`), monitor do pipeline, em 127.0.0.1:8766, com o
#'    `voila.yaml` de `docker/voila/`, e o `socat` na porta 8765 de todas as
#'    interfaces: o Voilà 1.2.0 recusa ouvir fora do loopback sem segredo e TLS, e o
#'    compose só publica a porta na interface local da máquina hospedeira.
#' 1. Mantém o processo ativo; ao parar o contêiner, encerra o Voilà, finaliza os `keepalive`, como o
#'    startup faz antes de reiniciar, e o `duckdb` fecha a base nativa de forma limpa.
#'
#' @references
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Pasta dos scripts dos servidores Quack
v_path_scripts="/opt/hpc/scripts/duckdb"

# Carrega as variaveis de ambiente do DuckDB HPC
source "${v_path_scripts}/duckdb_config.sh"

# Grava o token no arquivo de segredos lido pelos scripts
mkdir -p "$(dirname "${DUCKDB_SECRET}")" && printf "DUCKDB_QUACK_TOKEN='%s'\n" "${QUACK_SERVER_TOKEN:?QUACK_SERVER_TOKEN vazio}" > "${DUCKDB_SECRET}" && chmod 600 "${DUCKDB_SECRET}"

# Cria a pasta da base nativa (qk) e a dos temporarios, que no servidor ja existem
mkdir -p "$(dirname "${DUCKDB_QK_DATABASE}")" "${DUCKDB_SPILL}"

# Inicia os servidores qk e im
bash "${v_path_scripts}/duckdb_server_startup.sh"

# Inicia o Voila, monitor do pipeline, como servico em segundo plano
mkdir -p /soft/bdq/data/ufrgs/gpc.ingestion/Dada/voila
/opt/hpc/voila/latest/bin/voila start -config /opt/hpc/scripts/voila/voila.yaml || exit 1

# Repassa a porta 8765 de todas as interfaces ao Voila no loopback, para a maquina hospedeira
socat TCP-LISTEN:8765,fork,reuseaddr TCP:127.0.0.1:8766 &

# Espera ate 60 s que as duas portas aceitem conexao; sem resposta, mostra os logs e encerra com erro
if ! timeout 60 bash -c "until [ \"\$(ss -ltnH | grep -cE ':(${DUCKDB_QK_PORT}|${DUCKDB_IM_PORT})\\b')\" -eq 2 ]; do sleep 1; done"; then
  cat "${DUCKDB_LOG}/qk.log" "${DUCKDB_LOG}/im.log"
  exit 1
fi
echo "Servidores Quack ativos: qk na porta ${DUCKDB_QK_PORT} e im na porta ${DUCKDB_IM_PORT}"

# Ao parar o conteiner, encerra o Voila, finaliza os keepalive e espera o duckdb fechar a base de forma limpa
trap '/opt/hpc/voila/latest/bin/voila stop -config /opt/hpc/scripts/voila/voila.yaml; pkill -f duckdb_qk_keepalive; pkill -f duckdb_im_keepalive; timeout 120 bash -c "while pgrep -f \"[u]nsigned -init\" > /dev/null; do sleep 1; done"; exit 0' TERM INT

# Mantem o conteiner ativo enquanto os servidores atendem
sleep infinity & wait
