# agy is not given context-mode (#3683): drop an entry whose command is our profile wrapper ($cm); others stay.
if .mcpServers["context-mode"].command == $cm then del(.mcpServers["context-mode"]) else . end
