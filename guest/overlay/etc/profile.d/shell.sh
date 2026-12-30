# For login shells in a sandbox.
# ~/.local/bin of whoever logs in, once and in front.
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
# ~/go/bin (go install) at the end.
case ":$PATH:" in *":$HOME/go/bin:"*) ;; *) export PATH="$PATH:$HOME/go/bin" ;; esac
alias ll='ls -lah'
alias k=kubectl
