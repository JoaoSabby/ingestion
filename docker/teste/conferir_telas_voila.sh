#!/usr/bin/env bash
#' @title Conferência das telas do Voilà no teste integrado
#'
#' @description
#' Abre no Chrome sem janela a tela ao vivo do Voilà e o retrato de cada pipeline do
#' histórico, confere o que a tela mostra e grava uma captura de cada uma.
#'
#' @details
#' ### Uso
#'
#' ```bash
#' bash docker/teste/conferir_telas_voila.sh [pasta das capturas]
#' ```
#'
#' Roda na máquina hospedeira, depois de `docker/teste/executar_teste.R`, com o Voilà do
#' contêiner `ludu` publicado em `127.0.0.1:8765`. A pasta das capturas padrão é
#' `voila_telas` na pasta temporária (`TMPDIR` ou `/tmp`), fora do repositório.
#'
#' ### Dependências
#'
#' | Componente | Origem |
#' | --- | --- |
#' | `google-chrome` | máquina hospedeira (já instalado no `ubuntu-latest` do Actions) |
#' | `curl` e `jq` | máquina hospedeira |
#'
#' ### Etapas
#'
#' 1. Lê o histórico de pipelines em `/api/state` e interrompe quando ele está vazio.
#' 1. Para cada retrato do histórico, abre `/?hist=<arquivo>`, confere que a tela mostra o
#'    pipeline e o desfecho do seu estado (`done`: "Pipeline concluído"; `error`: "falhou") e
#'    grava a captura `<ordem>_<estado>_<pipeline>.png`.
#' 1. Abre a tela ao vivo, confere o cabeçalho do Voilà e grava `0_ao_vivo.png`.
#'
#' Toda tela é recusada quando mostra "ERRO NA TELA" ou "SEM CONEXÃO". Encerra com erro na
#' primeira tela que falhar.
#'
#' @references
#' Chrome for Developers, Headless Chrome.
#' \url{https://developer.chrome.com/docs/chromium/headless}
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

set -euo pipefail

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SETUP
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Endereco do Voila publicado pelo conteiner ludu
v_url_voila="http://127.0.0.1:8765"

# Pasta das capturas
v_path_screens="${1:-${TMPDIR:-/tmp}/voila_telas}"

# Opcoes comuns do Chrome sem janela; o orcamento de tempo virtual espera a tela consultar a API
v_args_chrome=(--headless=new --no-sandbox --disable-gpu --hide-scrollbars
  --window-size=1600,1000 --virtual-time-budget=8000)

mkdir -p "${v_path_screens}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# FUNCOES
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Abre uma tela, confere os textos esperados e grava a captura
check_screen_voila() {
  local v_url_screen="$1" v_file_screen="$2"
  shift 2

  # HTML da tela depois do JavaScript
  local v_text_dom
  v_text_dom="$(google-chrome "${v_args_chrome[@]}" --dump-dom "${v_url_screen}" 2>/dev/null)"

  # Tela com erro de desenho ou sem a API
  if grep -q -e "ERRO NA TELA" -e "SEM CONEXÃO" <<< "${v_text_dom}"; then
    echo "Tela com erro: ${v_url_screen}" >&2
    return 1
  fi

  # Cada texto esperado presente na tela
  local v_text_expected
  for v_text_expected in "$@"; do
    if ! grep -q -F -- "${v_text_expected}" <<< "${v_text_dom}"; then
      echo "Tela sem '${v_text_expected}': ${v_url_screen}" >&2
      return 1
    fi
  done

  # Captura da tela
  google-chrome "${v_args_chrome[@]}" --screenshot="${v_path_screens}/${v_file_screen}" \
    "${v_url_screen}" 2>/dev/null
  echo "[OK] ${v_file_screen}: ${v_url_screen}"
}

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# TELAS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Historico: arquivo, pipeline e estado de cada retrato, um por linha
v_text_history="$(curl -fsS "${v_url_voila}/api/state" \
  | jq -r '.history[] | [.file, .pipeline, .status] | @tsv')"

# Interrompe quando o Voila nao guardou nenhum retrato
if [ -z "${v_text_history}" ]; then
  echo "O Voilà não tem retratos no histórico." >&2
  exit 1
fi

# Retrato de cada pipeline, com o desfecho do seu estado
v_n_screen=0
while IFS=$'\t' read -r v_file_history v_name_pipeline v_text_status; do
  v_n_screen=$((v_n_screen + 1))
  v_text_outcome="Pipeline concluído"
  if [ "${v_text_status}" = "error" ]; then
    v_text_outcome="falhou"
  fi
  check_screen_voila \
    "${v_url_voila}/?hist=$(jq -rn --arg v "${v_file_history}" '$v | @uri')" \
    "${v_n_screen}_${v_text_status}_${v_name_pipeline}.png" \
    "id=\"pipeline\">${v_name_pipeline} " \
    "${v_text_outcome}"
done <<< "${v_text_history}"

# Tela ao vivo, com o ultimo pipeline acompanhado; ela mantem aberta a conexao de eventos e o
# tempo virtual nunca termina, entao a espera passa a ser de 8 s em tempo real
v_args_chrome[-1]="--timeout=8000"
check_screen_voila "${v_url_voila}/" "0_ao_vivo.png" "Processados"

echo "Telas do Voilà conferidas: $((v_n_screen + 1)) capturas em ${v_path_screens}."
