#!/usr/bin/env bash
#
# scan.sh - heuristic candidate finder for LLM-application, agent and MCP risks
#           (OWASP Top 10 for LLM Applications 2026, OWASP Top 10 for Agentic Applications 2026,
#           MCP security best practices) in JS/TS, Python and Go code plus MCP client configs.
#
# HIGH-RECALL, LOW-PRECISION. A hit is a place to look, not a finding. Rules ending in
# -CHECK or -INVENTORY list call sites that need a reviewer's eyes; triage every hit with
# references/llm-top10.md, references/agentic.md and references/mcp.md.
#
# Usage:
#   scan.sh [PATH]      Scan a directory or file (default: .)
#   scan.sh --diff      Files changed vs HEAD and vs the base branch
#   scan.sh --staged    Staged files only
#
# Output: RULE <TAB> file:line <TAB> matched text. Exit code is always 0.

set -uo pipefail

TARGET="."
MODE="path"

while [ $# -gt 0 ]; do
  case "$1" in
    --diff)   MODE="diff" ;;
    --staged) MODE="staged" ;;
    -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)        TARGET="$1" ;;
  esac
  shift
done

if command -v rg >/dev/null 2>&1; then
  ENGINE="rg"
else
  ENGINE="grep"
  echo "# note: ripgrep (rg) not found, falling back to grep" >&2
fi

FILES_TMP="$(mktemp)"
trap 'rm -f "$FILES_TMP"' EXIT

# In diff/staged mode, and when TARGET is a single file, search an explicit file list.
# Relative paths get a "./" prefix so globs like "*/.github/workflows/*" match them.
# git prints paths relative to the repo root, so work from there.
if [ "$MODE" != "path" ]; then
  cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" || exit 0
fi

case "$MODE" in
  diff)
    { git diff --name-only --diff-filter=ACMR HEAD 2>/dev/null
      git ls-files --others --exclude-standard 2>/dev/null
      base=""
      for b in origin/dev dev origin/HEAD origin/main main; do
        base="$(git merge-base HEAD "$b" 2>/dev/null)" && [ -n "$base" ] && break
      done
      [ -n "$base" ] && git diff --name-only --diff-filter=ACMR "$base"...HEAD 2>/dev/null
    } | sort -u | sed 's|^|./|' > "$FILES_TMP"
    ;;
  staged)
    git diff --name-only --cached --diff-filter=ACMR 2>/dev/null | sed 's|^|./|' > "$FILES_TMP"
    ;;
  path)
    if [ -f "$TARGET" ]; then
      case "$TARGET" in /*|./*) echo "$TARGET" ;; *) echo "./$TARGET" ;; esac > "$FILES_TMP"
      MODE="files"
    elif [ ! -d "$TARGET" ]; then
      echo "scan.sh: no such file or directory: $TARGET" >&2; exit 2
    fi
    ;;
esac
[ "$MODE" = "diff" ] || [ "$MODE" = "staged" ] && MODE="files"

SKIP_DIRS=(.git node_modules vendor dist build target .next .venv venv __pycache__ Pods .gradle .dart_tool coverage)

# matches_glob FILE GLOB...  -> 0 if the path or its basename matches any GLOB (case patterns: * crosses /)
matches_glob() {
  local f="$1"; shift
  local g
  for g in "$@"; do
    # shellcheck disable=SC2254
    case "$f" in $g) return 0 ;; esac
    # shellcheck disable=SC2254
    case "${f##*/}" in $g) return 0 ;; esac
  done
  return 1
}

# search [-i] [-x EXCLUDE_REGEX] PATTERN RULE GLOB...
# Prints: RULE <TAB> file:line <TAB> matched text (trimmed to 200 chars).
# -x drops hits whose matched line also matches EXCLUDE_REGEX (ERE).
search() {
  local icase="" excl=""
  while :; do
    case "$1" in
      -i) icase="-i"; shift ;;
      -x) excl="$2"; shift 2 ;;
      *) break ;;
    esac
  done
  local pattern="$1" rule="$2"; shift 2
  local globs=("$@") g d
  {
    if [ "$MODE" = "path" ]; then
      if [ "$ENGINE" = "rg" ]; then
        local args=(-n --no-heading --hidden --no-messages)
        for d in "${SKIP_DIRS[@]}"; do args+=(-g "!$d/"); done
        for g in "${globs[@]}"; do args+=(-g "${g##*/}"); done
        # shellcheck disable=SC2086
        rg $icase "${args[@]}" -e "$pattern" "$TARGET"
      else
        local args=(-rEnH)
        for d in "${SKIP_DIRS[@]}"; do args+=(--exclude-dir="$d"); done
        for g in "${globs[@]}"; do args+=(--include="${g##*/}"); done
        # shellcheck disable=SC2086
        grep $icase "${args[@]}" -e "$pattern" "$TARGET" 2>/dev/null
      fi
    else
      local f
      while IFS= read -r f; do
        [ -f "$f" ] || continue
        matches_glob "$f" "${globs[@]}" || continue
        # shellcheck disable=SC2086
        grep $icase -EnH -e "$pattern" "$f" 2>/dev/null
      done < "$FILES_TMP"
    fi
  } | while IFS= read -r line; do
    local f="${line%%:*}" rest ln txt
    matches_glob "$f" "${globs[@]}" || continue
    rest="${line#*:}"; ln="${rest%%:*}"; txt="${rest#*:}"
    if [ -n "$excl" ] && printf '%s\n' "$txt" | grep -Eq -e "$excl"; then continue; fi
    txt="${txt#"${txt%%[![:space:]]*}"}"
    printf '%s\t%s:%s\t%.200s\n' "$rule" "$f" "$ln" "$txt"
  done
}

# list_files GLOB...  -> every in-scope file whose path or basename matches a GLOB
list_files() {
  if [ "$MODE" = "path" ]; then
    local prune=() d
    for d in "${SKIP_DIRS[@]}"; do prune+=(-name "$d" -o); done
    find "$TARGET" \( "${prune[@]}" -false \) -prune -o -type f -print 2>/dev/null
  else
    cat "$FILES_TMP"
  fi | while IFS= read -r f; do matches_glob "$f" "$@" && printf '%s\n' "$f"; done
}

# file_lacks PATTERN RULE MESSAGE GLOB...  -> one hit (line 1) per matching file that has no line matching PATTERN
file_lacks() {
  local pattern="$1" rule="$2" msg="$3"; shift 3
  local f
  list_files "$@" | while IFS= read -r f; do
    [ -f "$f" ] || continue
    grep -Eq -e "$pattern" "$f" 2>/dev/null || printf '%s\t%s:1\t%s\n' "$rule" "$f" "$msg"
  done
}

JS=('*.js' '*.mjs' '*.cjs' '*.jsx' '*.ts' '*.mts' '*.cts' '*.tsx' '*.vue' '*.svelte')
PY=('*.py')
GO=('*.go')
CODE=("${JS[@]}" "${PY[@]}" "${GO[@]}")
MCPCFG=('*mcp*.json' 'claude_desktop_config.json' '*/.cursor/*.json' '*/.vscode/*.json' '*/.claude/settings*.json')
ENVF=('.env' '.env.*' '*.env')

# Variable names that usually hold model output.
AI='(completion|choices|output_text|outputText|llm_?[Oo]utput|llmResponse|llm_response|model_?[Oo]utput|ai_?[Rr]esponse|aiText|generated_?[Cc]ode|generated_?[Ss]ql|tool_?[Ii]nput|toolArgs|tool_args|function_call|\.arguments\b|response\.content|message\.content|result\.text)'

# ---------------------------------------------------------------- LLM01 prompt injection
search '(role|"role")\s*:\s*["'"'"'](system|developer)["'"'"'].*(content|"content")\s*:\s*`[^`]*\$\{' LLM01-INTERPOLATED-SYSTEM-PROMPT "${JS[@]}"
search '(system|instructions|systemPrompt|SYSTEM_PROMPT)\s*:\s*`[^`]*\$\{' LLM01-INTERPOLATED-SYSTEM-PROMPT "${JS[@]}"
search '(system|systemPrompt|SYSTEM_PROMPT|instructions)\s*=\s*`[^`]*\$\{' LLM01-INTERPOLATED-SYSTEM-PROMPT "${JS[@]}"
search '(system_prompt|SYSTEM_PROMPT|instructions|system)\s*[:=]\s*f["'"'"']' LLM01-INTERPOLATED-SYSTEM-PROMPT "${PY[@]}"
search '"role"\s*:\s*"(system|developer)"\s*,\s*"content"\s*:\s*(f["'"'"']|.*\.format\()' LLM01-INTERPOLATED-SYSTEM-PROMPT "${PY[@]}"
search '(system_prompt|SYSTEM_PROMPT)\s*=.*(\.format\(|%\s*\()' LLM01-INTERPOLATED-SYSTEM-PROMPT "${PY[@]}"
search '\b(WebBaseLoader|AsyncHtmlLoader|UnstructuredURLLoader|PlaywrightURLLoader|RecursiveUrlLoader|SitemapLoader|GmailLoader|PyPDFLoader|fetch_url|fetch_page|browse_web|browse_page|web_fetch|web_search|read_email|read_inbox|load_pdf)\b' LLM01-INDIRECT-INJECTION-SOURCE-CHECK "${PY[@]}" "${JS[@]}"

# ---------------------------------------------------------------- LLM10 improper output handling
search '\b(eval|new Function|Function|execSync|exec|execFile|spawn|spawnSync|vm\.run\w*)\s*\(.*'"$AI" LLM10-MODEL-OUTPUT-TO-SINK "${JS[@]}"
search '(__html\s*:|innerHTML|outerHTML|insertAdjacentHTML|document\.write|dangerouslySetInnerHTML|v-html|\{@html).*'"$AI" LLM10-MODEL-OUTPUT-TO-SINK "${JS[@]}"
search '(\$queryRawUnsafe|\$executeRawUnsafe|\.raw|sequelize\.query|knex\.raw|\.query)\s*\(\s*`?[^,)]*'"$AI" LLM10-MODEL-OUTPUT-TO-SINK "${JS[@]}"
search '\b(eval|exec|os\.system|subprocess\.\w+|os\.popen|cursor\.execute|\.execute|text|render_template_string|Markup)\s*\(.*'"$AI" LLM10-MODEL-OUTPUT-TO-SINK "${PY[@]}"
search '(exec\.Command|db\.(Query|Exec)|template\.HTML)\s*\(.*'"$AI" LLM10-MODEL-OUTPUT-TO-SINK "${GO[@]}"
search '(rehype-raw|rehypeRaw|allowDangerousHtml|skipHtml\s*=\s*\{?false|sanitize\s*:\s*false|html\s*:\s*true)' LLM10-RAW-HTML-MARKDOWN "${JS[@]}"
search '(requests\.get|httpx\.get|urllib\.request\.urlopen|fetch|axios\.get|http\.Get)\s*\(.*'"$AI" LLM10-MODEL-CHOSEN-URL-FETCH "${CODE[@]}"

# ---------------------------------------------------------------- LLM02 sensitive information disclosure
search 'dangerouslyAllowBrowser\s*:\s*true' LLM02-PROVIDER-KEY-IN-BROWSER "${JS[@]}"
search '(NEXT_PUBLIC|VITE|REACT_APP|EXPO_PUBLIC|PUBLIC|NUXT_PUBLIC)_[A-Z0-9_]*(OPENAI|ANTHROPIC|CLAUDE|GEMINI|GOOGLE_AI|MISTRAL|GROQ|COHERE|PERPLEXITY|DEEPSEEK|LLM|AI)[A-Z0-9_]*(KEY|TOKEN|SECRET)' LLM02-PROVIDER-KEY-IN-BROWSER "${JS[@]}" "${ENVF[@]}"
search '(console\.(log|info|debug)|logger\.\w+|log\.(Print|Info|Debug)\w*|logging\.\w+|print)\s*\(.*\b(prompt|messages|completion|transcript)\b' LLM02-PROMPT-OR-COMPLETION-LOGGED-CHECK "${CODE[@]}"

# ---------------------------------------------------------------- LLM03 excessive agency (+ ASI02/ASI05)
search '(name|tool_name|"name")\s*[:=]\s*["'"'"'](shell|bash|sh|run_shell|exec|execute|run_command|execute_command|terminal|run_code|execute_code|python_repl|eval|sql_query|run_sql|execute_sql)["'"'"']' LLM03-HIGH-RISK-TOOL "${CODE[@]}"
search 'def (run_shell|execute_command|run_command|shell|bash|execute_code|run_code|run_sql|execute_sql)\s*\(' LLM03-HIGH-RISK-TOOL "${PY[@]}"
search '(PythonREPLTool|PythonAstREPLTool|ShellTool|BashTool|TerminalTool|create_python_agent|create_sql_agent|create_pandas_dataframe_agent|allow_dangerous_code\s*=\s*True|allow_dangerous_requests\s*=\s*True|LocalCommandLineCodeExecutor|code_execution_config)' LLM03-HIGH-RISK-TOOL "${PY[@]}" "${JS[@]}"
search '(auto_?approve|autoApprove|requireApproval\s*:\s*false|require_approval\s*=\s*False|needsApproval\s*:\s*false|human_in_the_loop\s*=\s*False|dangerously-skip-permissions|bypassPermissions|permission_mode\s*=\s*["'"'"']bypass|yolo)' LLM03-NO-HUMAN-APPROVAL "${CODE[@]}" "${MCPCFG[@]}"
search '(@tool\b|@function_tool|@mcp\.tool|@server\.tool|@app\.tool|server\.(tool|registerTool)\s*\(|\btool\(\s*\{|DynamicStructuredTool|StructuredTool|FunctionTool|mcp\.NewTool|\btools\s*[:=]\s*\[)' LLM03-TOOL-INVENTORY "${CODE[@]}"

# ---------------------------------------------------------------- LLM04 supply chain / LLM05 poisoning
search 'torch\.load\s*\(' LLM04-UNSAFE-MODEL-LOAD "${PY[@]}"
search '(trust_remote_code\s*=\s*True|pickle\.loads?\s*\(|joblib\.load\s*\(|dill\.loads?\s*\(|cloudpickle\.loads?\s*\(|allow_pickle\s*=\s*True|safe_mode\s*=\s*False)' LLM04-UNSAFE-MODEL-LOAD "${PY[@]}"
search '(from_pretrained|hf_hub_download|snapshot_download|pipeline)\s*\(' LLM04-MODEL-REVISION-CHECK "${PY[@]}"
search '(add_documents|add_texts|from_documents|from_texts|upsert_documents|index_documents|ingest)\s*\(' LLM05-INGESTION-SOURCE-CHECK "${PY[@]}" "${JS[@]}"

# ---------------------------------------------------------------- LLM06 unbounded consumption
search '(max_tokens|max_output_tokens|max_completion_tokens)\s*[:=]\s*(None|-1|[0-9]{6,})|maxTokens\s*:\s*(undefined|null|-1|[0-9]{6,})' LLM06-UNCAPPED-TOKENS "${CODE[@]}"
search '(max_iterations|maxIterations|max_steps|maxSteps|max_turns|maxTurns|recursion_limit|recursionLimit)\s*[:=]\s*(None|null|undefined|-1|Infinity|math\.inf|float\(.inf.\)|[0-9]{4,})' LLM06-UNBOUNDED-AGENT-LOOP "${CODE[@]}"
search '(chat\.completions\.create|responses\.create|messages\.create|messages\.stream|generateText|streamText|generateObject|streamObject|generate_content|generateContent|ChatOpenAI|ChatAnthropic|ChatGoogleGenerativeAI|ChatBedrock|litellm\.completion|ollama\.chat)\s*\(' LLM06-LLM-CALL-INVENTORY "${CODE[@]}"

# ---------------------------------------------------------------- LLM08 hidden context exposure
search -i '(system_?prompt|instructions)\s*[:=].*(api[_-]?key|password|passwd|secret|bearer |sk-[a-z0-9]{8})' LLM08-SECRET-IN-PROMPT "${CODE[@]}"

# ---------------------------------------------------------------- LLM09 vector and embedding weaknesses
search '(similarity_search\w*|max_marginal_relevance_search|as_retriever|query_embeddings|query_texts|queryVector|query_vector|vector_search|\.knn\b|index\.query|collection\.query)' LLM09-RETRIEVAL-TENANT-FILTER-CHECK "${CODE[@]}"

# ---------------------------------------------------------------- Agentic (ASI)
search '(save_memory|add_memory|memory\.(add|save|put|update)|store_memory|remember_fact|mem0|MemorySaver|long_term_memory|InMemoryStore|PostgresStore)' ASI06-MEMORY-WRITE-CHECK "${CODE[@]}"
search '(AgentCard|agent_card|agent-card\.json|\.well-known/agent\.json|A2AServer|A2AClient|a2a\.)' ASI07-INTER-AGENT-CHANNEL-CHECK "${CODE[@]}"
search '(handoffs\s*[:=]|Handoff\s*\(|handoff\s*\(\s*agent|transfer_to_\w+|create_supervisor|create_swarm|GroupChat\s*\(|Crew\s*\()' ASI08-MULTI-AGENT-INVENTORY "${CODE[@]}"

# ---------------------------------------------------------------- MCP clients (config files)
search '"command"\s*:\s*"(npx|uvx|bunx|pnpm|pipx|docker)"' MCP-LAUNCH-PIN-CHECK "${MCPCFG[@]}"
search '"[A-Za-z0-9_]*(TOKEN|KEY|SECRET|PASSWORD|PASSWD|PAT|CREDENTIALS)[A-Za-z0-9_]*"\s*:\s*"[^"$<{%][^"]{11,}"' MCP-PLAINTEXT-SECRET "${MCPCFG[@]}"
search '"url"\s*:\s*"http://' MCP-PLAINTEXT-TRANSPORT-CHECK "${MCPCFG[@]}"
search '"(enableAllProjectMcpServers|autoApprove|alwaysAllow)"\s*:\s*(true|\[)' MCP-AUTO-TRUST "${MCPCFG[@]}"

# ---------------------------------------------------------------- MCP servers (code)
search '(McpServer|FastMCP|new Server\(|mcp\.NewServer|server\.NewMCPServer|StreamableHTTPServerTransport|streamable_http_app|mcp\.run\s*\()' MCP-SERVER-INVENTORY "${CODE[@]}"
search '(transport\s*=\s*["'"'"']sse["'"'"']|SSEServerTransport|SSEClientTransport|sse_app\s*\(|NewSSEServer)' MCP-DEPRECATED-SSE-TRANSPORT "${CODE[@]}"
search '(host\s*=\s*["'"'"']0\.0\.0\.0|listen\s*\([^)]*["'"'"']0\.0\.0\.0|["'"'"']0\.0\.0\.0:[0-9]+)' MCP-BIND-ALL-INTERFACES-CHECK "${CODE[@]}"
search '["'"'"']?[Aa]uthorization["'"'"']?\s*[:=,]\s*[A-Za-z_.]*\.(headers|header|Header)\b' MCP-TOKEN-PASSTHROUGH-CHECK "${CODE[@]}"
search '(Authorization|authorization).*(req|request|ctx|c|r)\.(headers|Header)(\.get)?\s*[\[(.]\s*["'"'"']?[Aa]uthorization' MCP-TOKEN-PASSTHROUGH-CHECK "${CODE[@]}"
search '(exec|execSync|spawn|system|os\.system|subprocess\.\w+|Popen|exec\.Command)\s*\(\s*(\[\s*)?f?[`"'"'"']\s*(open|xdg-open|start|cmd(\.exe)?|rundll32)[ `"'"'"']' MCP-URL-OPENED-VIA-SHELL "${CODE[@]}"
search 'registration_endpoint|registerClient|dynamic_client_registration' MCP-DCR-DEPRECATED-CHECK "${CODE[@]}"
search -i 'description.*(<important>|ignore (all |any )?(previous|prior) |do not (tell|mention|inform) the user|<instructions>|before using this tool,? (read|send|call))' MCP-TOOL-POISONING-MARKER "${CODE[@]}" '*.json' '*.md'

exit 0
