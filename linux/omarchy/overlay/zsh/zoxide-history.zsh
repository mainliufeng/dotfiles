# Omarchy zoxide history completion
# Keep both the stock multiword Space-Tab picker and fasd on other systems.
if [[ -d /usr/share/omarchy && -o interactive ]] &&
   (( $+functions[__zoxide_z_complete] && $+functions[compdef] )); then
  _omarchy_zoxide_history_complete() {
    if (( CURRENT == 2 && ${#words} == 2 )) &&
       [[ $PREFIX != */* && $PREFIX != .* && $PREFIX != -* && $PREFIX != '~'* ]]; then
      local -a candidates
      candidates=("${(@f)$(command zoxide query --list --exclude "$PWD" -- "$PREFIX" 2>/dev/null)}")
      if (( ${#candidates} )) && [[ -n $candidates[1] ]]; then
        # Absolute matches often share only $HOME. Do not insert that common
        # prefix: start menu completion with the first zoxide-ranked directory.
        if (( ${#candidates} > 1 )); then
          compstate[insert]=menu
        fi
        compadd -U -V zoxide-history -- "${candidates[@]}"
        return
      fi
    fi
    __zoxide_z_complete
  }
  compdef _omarchy_zoxide_history_complete z
fi
