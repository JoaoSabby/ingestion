#!/usr/bin/env bash
#' @title Criação da cópia limpa do gpc.ingestion
#'
#' @description
#' Clona o repositório em `SandBox/testes` e deixa na cópia somente os arquivos de execução:
#' `gpc.ingestion.Rproj`, `_Main.R`, `_Setup.R` e as pastas `Funcoes` e `Sources` (com o `_targets.R` e o
#' `config.yaml`). Todo o resto (controle de versão, ambiente de teste,
#' documentação e instruções de revisores) é removido.
#'
#' @details
#' ### Uso
#'
#' ```bash
#' bash create_clean_copy.sh
#' ```
#'
#' ### Fluxo
#'
#' 1. Aborta se `SandBox/testes` já existir, para nunca sobrescrever uma cópia.
#' 2. Clona o repositório sem histórico (`--depth 1`).
#' 3. Remove da raiz da cópia tudo que não está na lista de itens mantidos, inclusive ocultos.
#' 4. Remove arquivos e pastas ocultos dentro dos itens mantidos.
#' 5. Procura nos itens mantidos termos de controle de versão, contêiner e ferramentas de
#'    revisão automática; havendo ocorrência, lista os arquivos e termina com erro.
#'
#' ### Dependências
#'
#' | Componente | Uso |
#' | --- | --- |
#' | `git` | clone do repositório |
#' | `find`, `grep`, `rm` | limpeza e conferência |
#'
#' @returns
#' Código 0 com a cópia limpa em `SandBox/testes`; código diferente de 0 em falha.
#'
#' @examples
#' bash create_clean_copy.sh
set -euo pipefail

## Configuracao

# Repositorio de origem e pasta da copia
v_url_repo="https://github.com/JoaoSabby/gpc.ingestion.git"
v_path_copy="SandBox/testes"

# Itens mantidos na raiz da copia
v_list_keep=(gpc.ingestion.Rproj _Main.R _Setup.R Funcoes Sources)

# Termos que nao podem restar na copia
v_regex_trace="\b(git|github|docker|claude|codex|gemini|anthropic|openai|agents?)\b"

## Funcoes

# Aborta se a pasta da copia ja existir
check_copy_absent() {
  if [[ -e "${v_path_copy}" ]]; then
    echo "A pasta ${v_path_copy} já existe; remova-a antes de gerar outra cópia." >&2
    exit 1
  fi
}

# Clona o repositorio sem historico
clone_repo() {
  git clone --depth 1 "${v_url_repo}" "${v_path_copy}"
}

# Remove da raiz da copia tudo que nao esta na lista de itens mantidos
remove_root_items() {
  local v_path_item
  local v_name_item
  find "${v_path_copy}" -mindepth 1 -maxdepth 1 -print0 |
    while IFS= read -r -d '' v_path_item; do
      v_name_item="$(basename "${v_path_item}")"
      if [[ " ${v_list_keep[*]} " != *" ${v_name_item} "* ]]; then
        rm -rf -- "${v_path_item}"
      fi
    done
}

# Remove arquivos e pastas ocultos dentro dos itens mantidos
remove_hidden_items() {
  find "${v_path_copy}" -mindepth 2 -name ".*" -prune -exec rm -rf -- {} +
}

# Lista as linhas que ainda citam termos proibidos e aborta se houver alguma; links de
# referencia de pacotes (\url{...}) nao contam
check_copy_traces() {
  local v_list_line
  v_list_line="$(grep -rniE "${v_regex_trace}" "${v_path_copy}" | grep -v "\\url{" || true)"
  if [[ -n "${v_list_line}" ]]; then
    echo "Linhas da cópia com termos proibidos:" >&2
    echo "${v_list_line}" >&2
    exit 1
  fi
}

## Execucao

check_copy_absent
clone_repo
remove_root_items
remove_hidden_items
check_copy_traces
echo "Cópia limpa criada em ${v_path_copy}."

####
## Fim
#
