#!/bin/bash
started=0
while IFS= read -r line; do
  case "$line" in
    *'"control_request"'*)
      id=$(printf '%s' "$line" | sed -E 's/.*"request_id":"([^"]*)".*/\1/')
      printf '{"type":"control_response","response":{"subtype":"success","request_id":"%s","response":{}}}\n' "$id"
      ;;
    *'"control_response"'*)
      printf '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ran"}]},"parent_tool_use_id":null}\n'
      printf '{"type":"result","subtype":"success","is_error":false,"result":"done after permission","total_cost_usd":0.01}\n'
      ;;
    *'"type":"user"'*)
      if [ $started -eq 0 ]; then
        printf '{"type":"system","subtype":"init","session_id":"fake-session","model":"fake"}\n'
        started=1
      fi
      case "$line" in
        *ask-permission*)
          printf '{"type":"assistant","message":{"id":"m2","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"make"}}]},"parent_tool_use_id":null}\n'
          printf '{"type":"control_request","request_id":"perm-1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"make"},"tool_use_id":"t1"}}\n'
          ;;
        *)
          printf '{"type":"assistant","message":{"id":"m1","content":[{"type":"text","text":"Hello from fake claude"}]},"parent_tool_use_id":null}\n'
          printf '{"type":"result","subtype":"success","is_error":false,"result":"Hello from fake claude","total_cost_usd":0.02}\n'
          ;;
      esac
      ;;
  esac
done
