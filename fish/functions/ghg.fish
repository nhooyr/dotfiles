function ghg --description 'Upload files or clipboard text as a GitHub gist'
    set -l 0 "$(status function)"
    set -l usage "Usage: $0 [-p|--public] [FILE...]

Create a secret gist from FILEs, or from the clipboard when no files are given.
Use - as a filename to read from standard input instead of the clipboard.
Print the gist URL and copy it to the clipboard with pbc.

  -p, --public    Create a public gist.
  -h, --help      Show this help.

Examples:
  $0                    Upload the clipboard as a secret gist.
  $0 -p                 Upload the clipboard as a public gist.
  $0 file.txt other.md  Upload multiple files.
  printf hello | $0 -   Upload standard input."
    argparse --name "$0" h/help p/public -- $argv; or return
    if set -ql _flag_help
        printf '%s\n' "$usage"
        return 0
    end
    set -l flags
    set -ql _flag_public; and set flags --public
    set -l url
    if set -q argv[1]
        set url "$(gh gist create $flags -- $argv)"; or return
    else
        set url "$(pbpaste | gh gist create $flags -- -)"; or return
    end
    printf '%s\n' "$url" | pbc
end
